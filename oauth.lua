local OAuth = {}
OAuth.__index = OAuth

local STORE = "oauth.v2.bin"
local LEGACY_STORE = "oauth.v1.json"
local KEY_STORE = "oauth-key.v1.bin"
local MAGIC = "XDOAUTH3"
local DISCONNECTED = "XDOAUTH-DISCONNECTED:"
local KEY_SIZE, IV_SIZE, TAG_SIZE = 32, 12, 16
local PLAYGROUND_REDIRECT_URI = "https://developers.google.com/oauthplayground"
local PLAYGROUND_URL = PLAYGROUND_REDIRECT_URI .. "/#step1" ..
  "&scopes=https%3A%2F%2Fwww.googleapis.com%2Fauth%2Fdrive.readonly"
local PLAYGROUND_GOOGLE_CONFIG =
  "&url=https%3A%2F%2F&content_type=application%2Fjson&http_method=GET" ..
  "&useDefaultOauthCred=checked&oauthEndpointSelect=Google" ..
  "&oauthAuthEndpointValue=https%3A%2F%2Faccounts.google.com%2Fo%2Foauth2%2Fv2%2Fauth" ..
  "&oauthTokenEndpointValue=https%3A%2F%2Foauth2.googleapis.com%2Ftoken"
local PLAYGROUND_AUTH_OPTIONS = "&accessType=offline&prompt=consent&response_type=code"
local TOKEN_URL = "https://oauth2.googleapis.com/token"
local HOST_TIMEOUT_MS = 60000
local WIFI_TIMEOUT_MS = 30000
local WIFI_POLL_MS = 250
local HTTP_TIMEOUT_MS = 8000
local EXPIRY_MARGIN = 60
local MAX_TOKEN = 4096

local diagnostic_reasons = {
  auth_failed = true, busy = true, cache_format = true, cache_key = true, cache_missing = true,
  cache_unreadable = true, invalid_argument = true, invalid_oauth_response = true,
  invalid_request = true, invalid_response = true, invalid_grant = true, invalid_client = true,
  invalid_scope = true, io_error = true, limit_exceeded = true, missing_config = true,
  missing_directory = true, ambiguous_directory = true, not_folder = true, no_network = true,
  oauth_client = true, oauth_code_invalid = true, oauth_code_required = true, oauth_crypto = true,
  oauth_no_refresh = true, oauth_pkce = true, oauth_redirect = true, oauth_save_unavailable = true,
  oauth_secret = true, out_of_memory = true, reauthorize = true, redirect_uri_mismatch = true,
  access_denied = true, temporarily_unavailable = true, timeout = true, unauthorized_client = true,
  unsupported_grant_type = true,
}

function OAuth.diagnostic(ctx, stage, reason, status, elapsed_ms)
  if not ctx.log then return end
  local line = "drive-oauth " .. stage
  if reason then
    local safe = type(reason) == "string" and
      (diagnostic_reasons[reason] or reason:match("^http_[1-5]%d%d$") or reason:match("^oauth_http_[1-5]%d%d$"))
    line = line .. " result=" .. (safe and reason or "other")
  end
  if type(status) == "number" and status >= 100 and status < 600 then
    line = line .. " http=" .. tostring(status)
  end
  if elapsed_ms then line = line .. " ms=" .. tostring(math.max(0, elapsed_ms)) end
  ctx.log:info(line)
end

local function valid_token(value)
  return type(value) == "string" and #value > 0 and #value <= MAX_TOKEN and
    value:match("^[A-Za-z0-9._~+/%=-]+$") ~= nil
end

function OAuth.new(client_id, client_secret, authorization_code)
  return setmetatable({ client_id = client_id or "", client_secret = client_secret or "",
    authorization_code = (authorization_code or ""):match("^%s*(.-)%s*$") }, OAuth)
end

function OAuth:configured()
  return #self.client_id <= 200 and self.client_id:match("^[%w_.%-]+%.apps%.googleusercontent%.com$") ~= nil
end

function OAuth:has_new_code()
  return self.configured_code_id ~= nil and self.configured_code_id ~= self.disconnected_code_id and
    (not self.record or self.configured_code_id ~= self.record.code_id)
end

function OAuth:connection_error()
  if not self:configured() then return "oauth_client" end
  if (self.authorization_code ~= "" and not self.configured_code_id) or self.rejected_code then
    return "oauth_code_invalid"
  end
  if not self.record and not self:has_new_code() then return "oauth_code_required" end
  if self.revoked and not self:has_new_code() then return "reauthorize" end
  if self.client_secret == "" then return "oauth_secret" end
end

function OAuth:url(ctx)
  if not self:configured() or self.client_secret == "" then
    return PLAYGROUND_URL .. PLAYGROUND_AUTH_OPTIONS .. "&includeCredentials=unchecked", false
  end
  -- Include only the OAuth client credentials, never any account tokens.
  return PLAYGROUND_URL .. PLAYGROUND_GOOGLE_CONFIG ..
    "&" .. ctx.url:query({ oauthClientId = self.client_id }) ..
    "&" .. ctx.url:query({ oauthClientSecret = self.client_secret }) ..
    "&includeCredentials=checked&accessTokenType=bearer&autoRefreshToken=unchecked" ..
    PLAYGROUND_AUTH_OPTIONS .. "&wrapLines=on", true
end

local function valid_record(record, client_id)
  return type(record) == "table" and record.client_id == client_id and
    valid_token(record.refresh_token) and valid_token(record.access_token) and
    type(record.code_id) == "string" and #record.code_id == 64 and record.code_id:match("^%x+$") and
    type(record.cache_id) == "string" and record.cache_id ~= "" and
    (record.expires_at == nil or type(record.expires_at) == "number")
end

local function associated_data(auth)
  return "xtapp.google-drive.oauth.code.v1\0" .. auth.client_id
end

local function get_key(ctx, create)
  local key, err = ctx.storage:read(KEY_STORE)
  if key and #key == KEY_SIZE then return key end
  if not key and err ~= "not_found" then return nil, err or "io_error" end
  if not create then return nil end
  local fresh, random_err = ctx.random:bytes(KEY_SIZE)
  if not fresh or #fresh ~= KEY_SIZE then return nil, random_err or "oauth_crypto" end
  local saved, write_err = ctx.storage:write(KEY_STORE, fresh)
  if not saved then return nil, write_err end
  return fresh
end

local function read_cache(auth, ctx)
  local bytes, read_err = ctx.storage:read(STORE)
  if not bytes then return nil, read_err == "not_found" and "cache_missing" or "cache_unreadable" end
  if bytes:sub(1, #DISCONNECTED) == DISCONNECTED then
    local code_id = bytes:sub(#DISCONNECTED + 1)
    auth.disconnected = true
    auth.disconnected_code_id = #code_id == 64 and code_id:match("^%x+$") or nil
    return nil, "cache_missing"
  end
  if bytes:sub(1, #MAGIC) ~= MAGIC or #bytes < #MAGIC + IV_SIZE + TAG_SIZE or
    #bytes > 16384 then return nil, "cache_format" end
  local key = get_key(ctx, false)
  if not key then return nil, "cache_key" end
  local iv = bytes:sub(#MAGIC + 1, #MAGIC + IV_SIZE)
  local ct = bytes:sub(#MAGIC + IV_SIZE + 1)
  local plaintext = ctx.crypto:aes_gcm_decrypt(key, iv, ct, associated_data(auth))
  local record = plaintext and ctx.json:decode(plaintext)
  if valid_record(record, auth.client_id) then return record end
  return nil, plaintext and "cache_format" or "auth_failed"
end

function OAuth:load(ctx)
  self.disconnected, self.disconnected_code_id = nil, nil
  local record, err = read_cache(self, ctx)
  self.record = record
  OAuth.diagnostic(ctx, record and "cache_loaded" or "cache_unavailable", err)
  if valid_token(self.authorization_code) then
    self.configured_code_id = ctx.hex:encode(ctx.hash:sha256(self.authorization_code))
  end
end

function OAuth:disconnect(ctx)
  if ctx.storage:exists(LEGACY_STORE) then
    local removed, err = ctx.storage:remove(LEGACY_STORE)
    if not removed then return nil, err or "io_error" end
  end
  local code_id = self.configured_code_id or (self.record and self.record.code_id)
  local saved, err = ctx.storage:write(STORE, DISCONNECTED .. (code_id or ""))
  if not saved then return nil, err or "io_error" end
  self.record, self.disconnected_code_id = nil, code_id
  self.disconnected = true
  self.revoked, self.rejected_code, self.storage_warning = false, nil, nil
  return true
end

local function write_cache(auth, ctx, credentials)
  local plaintext, err = ctx.json:encode(credentials)
  if not plaintext then return nil, err end
  local key, key_err = get_key(ctx, true)
  if not key then return nil, key_err end
  local iv, rand_err = ctx.random:bytes(IV_SIZE)
  if not iv or #iv ~= IV_SIZE then return nil, rand_err or "oauth_crypto" end
  local ct, enc_err = ctx.crypto:aes_gcm_encrypt(key, iv, plaintext, associated_data(auth))
  if not ct then return nil, enc_err or "oauth_crypto" end
  return ctx.storage:write(STORE, MAGIC .. iv .. ct)
end

local function accept_tokens(auth, ctx, record)
  auth.record, auth.revoked, auth.disconnected_code_id = record, false, nil
  auth.disconnected = nil
  local saved, save_err = write_cache(auth, ctx, record)
  OAuth.diagnostic(ctx, saved and "tokens_saved" or "token_save_failed", save_err)
  if not saved then
    auth.storage_warning = "oauth_storage"
  elseif ctx.storage:exists(LEGACY_STORE) and not ctx.storage:remove(LEGACY_STORE) then
    auth.storage_warning = "oauth_legacy"
  else
    auth.storage_warning = nil
  end
end

local function token_error(data, status)
  if type(data) == "table" then
    if data.error == "redirect_uri_mismatch" then return "oauth_redirect" end
    if data.error == "invalid_grant" then
      local description = type(data.error_description) == "string" and data.error_description:lower() or ""
      if description:find("code verifier", 1, true) or description:find("code_verifier", 1, true) then
        return "oauth_pkce"
      end
      if description:find("redirect uri", 1, true) or description:find("redirect_uri", 1, true) then
        return "oauth_redirect"
      end
      return "reauthorize"
    end
    if data.error == "invalid_client" or data.error == "unauthorized_client" then
      return "oauth_client"
    end
    if data.error == "invalid_request" and type(data.error_description) == "string" and
      data.error_description:find("client_secret", 1, true) then
      return "oauth_secret"
    end
  end
  return "oauth_http_" .. tostring(status)
end

local function request_with_deadline(ctx, request, stage, callback)
  request.timeout_ms = HOST_TIMEOUT_MS
  local short = not request.save
  local started = ctx.clock:millis()
  local connected = short and ctx.device:radios().wifi_connected
  OAuth.diagnostic(ctx, stage .. "_started")

  local timer, done
  local function complete()
    if done then return false end
    done = true
    if timer then timer:cancel() end
    return true
  end
  local job, err = ctx.net:request(request, function(current, response)
    if complete() then
      OAuth.diagnostic(current, stage .. "_response", response.err, response.status,
        current.clock:millis() - started)
      return callback(current, response)
    end
  end)
  if not job then
    OAuth.diagnostic(ctx, stage .. "_start_failed", err or "io_error", nil, ctx.clock:millis() - started)
    return nil, err
  end

  local function cancel(current, event, reason)
    if not complete() then return false end
    job:cancel()
    OAuth.diagnostic(current, stage .. event, reason, nil, current.clock:millis() - started)
    return true
  end

  local function fail(current, event, reason)
    if cancel(current, event, reason) then
      return callback(current, { ok = false, err = reason })
    end
  end

  local function http_deadline(current)
    return fail(current, "_http_deadline", "timeout")
  end

  -- The outstanding host request brings up Wi-Fi. Only short requests
  -- use a Lua deadline after the connection is observed.
  local function poll_wifi(current)
    if done then return end
    local elapsed = current.clock:millis() - started
    local remaining = WIFI_TIMEOUT_MS - elapsed
    local timer_err
    if remaining >= 0 and current.device:radios().wifi_connected then
      OAuth.diagnostic(current, stage .. "_wifi_connected", nil, nil, elapsed)
      timer, timer_err = current:after(HTTP_TIMEOUT_MS, http_deadline)
    elseif remaining <= 0 then
      return fail(current, "_wifi_deadline", "no_network")
    else
      timer, timer_err = current:after(math.min(WIFI_POLL_MS, remaining), poll_wifi)
    end
    if not timer then return fail(current, "_timer_failed", timer_err or "io_error") end
  end

  if short and not done then
    local elapsed = ctx.clock:millis() - started
    local delay = math.max(1, (connected and HTTP_TIMEOUT_MS or WIFI_POLL_MS) - elapsed)
    timer, err = ctx:after(delay, connected and http_deadline or poll_wifi)
    if not timer then
      local reason = err or "io_error"
      cancel(ctx, "_timer_failed", reason)
      return nil, reason
    end
  end
  return { cancel = function() cancel(ctx, "_cancelled") end }
end

function OAuth:exchange(ctx, params, callback)
  params.client_id = self.client_id
  if self.client_secret ~= "" then params.client_secret = self.client_secret end
  local stage = params.grant_type == "authorization_code" and "code_exchange" or "token_refresh"
  return request_with_deadline(ctx, { url = TOKEN_URL, method = "POST",
    headers = { ["content-type"] = "application/x-www-form-urlencoded" },
    body = ctx.url:query(params) }, stage, function(current, res)
    if not res.ok or res.err then return callback(current, nil, res.err or "io_error") end
    local data = current.json:decode(res.body)
    if res.status ~= 200 then
      OAuth.diagnostic(current, stage .. "_rejected", type(data) == "table" and data.error or nil, res.status)
      return callback(current, nil, token_error(data, res.status))
    end
    if type(data) ~= "table" or not valid_token(data.access_token) or
      (data.refresh_token ~= nil and not valid_token(data.refresh_token)) or
      (data.token_type and (type(data.token_type) ~= "string" or data.token_type:lower() ~= "bearer")) then
      return callback(current, nil, "invalid_oauth_response")
    end
    local refresh = data.refresh_token or params.refresh_token
    if not refresh then return callback(current, nil, "oauth_no_refresh") end
    local expiry, now = math.tointeger(tonumber(data.expires_in) or 0), current.clock:now()
    local expires_at
    if expiry and expiry > 0 and now.valid and now.epoch_sec and
      expiry < math.maxinteger - now.epoch_sec then
      expires_at = now.epoch_sec + expiry
    end
    return callback(current, {
      client_id = self.client_id, access_token = data.access_token,
      refresh_token = refresh, expires_at = expires_at,
    })
  end)
end

function OAuth:reconnect(ctx, callback)
  local err = self:connection_error()
  if err then return nil, err end
  local previous, initial = self.record, self:has_new_code()
  local params
  if initial then
    -- Check private storage before spending the one-time authorization code.
    local key = get_key(ctx, true)
    if not key then return nil, "oauth_save_unavailable" end
    params = { grant_type = "authorization_code", code = self.authorization_code,
      redirect_uri = PLAYGROUND_REDIRECT_URI }
  else
    params = { grant_type = "refresh_token", refresh_token = previous.refresh_token }
  end
  return self:exchange(ctx, params, function(current, record, reason)
    if not record then
      if initial and (reason == "reauthorize" or reason == "oauth_no_refresh") then
        self.rejected_code = true
        if reason == "reauthorize" then reason = "oauth_code_invalid" end
      elseif reason == "reauthorize" then
        self.revoked = true
      end
      return callback(current, nil, reason)
    end
    record.cache_id = initial and current.random:uuid() or previous.cache_id
    record.code_id = initial and self.configured_code_id or previous.code_id
    accept_tokens(self, current, record)
    return callback(current, true)
  end)
end

function OAuth:request(ctx, request, callback)
  if not self.record or self.revoked then return nil, "reauthorize" end
  local handle = { cancelled = false }
  function handle:cancel()
    self.cancelled = true
    local pending = self.job
    self.job = nil
    if pending then pending:cancel() end
  end
  local function later(current, action)
    local timer, err = current:after(1, function(after)
      if handle.cancelled then return end
      handle.job = nil
      local started, start_err = action(after)
      if not started then return callback(after, { ok = false, err = start_err }) end
    end)
    handle.job = timer
    if not timer then return callback(current, { ok = false, err = err }) end
  end
  local refresh_then_send
  local function send(current, retried)
    if handle.cancelled then return end
    request.headers = request.headers or {}
    request.headers.authorization = "Bearer " .. self.record.access_token
    local stage = request.save and "drive_download" or "drive_request"
    local job, err = request_with_deadline(current, request, stage, function(after, response)
      handle.job = nil
      if handle.cancelled then return end
      if response.status == 401 and not retried then
        return later(after, refresh_then_send)
      end
      if response.status == 401 then self.revoked = true end
      return callback(after, response)
    end)
    handle.job = job
    return job, err
  end
  refresh_then_send = function(current)
    if handle.cancelled then return true end
    local params = { grant_type = "refresh_token", refresh_token = self.record.refresh_token }
    local job, err = self:exchange(current, params, function(after, record, reason)
      handle.job = nil
      if handle.cancelled then return end
      if not record then
        if reason == "reauthorize" then self.revoked = true end
        return callback(after, { ok = false, err = reason })
      end
      record.cache_id, record.code_id = self.record.cache_id, self.record.code_id
      accept_tokens(self, after, record)
      return later(after, function(c) return send(c, true) end)
    end)
    handle.job = job
    return job, err
  end

  local now = ctx.clock:now()
  local expired = self.record.expires_at and now.valid and now.epoch_sec and
    now.epoch_sec >= self.record.expires_at - EXPIRY_MARGIN
  local job, err
  if expired then job, err = refresh_then_send(ctx)
  else job, err = send(ctx, false) end
  if not job then return nil, err end
  return handle
end

return OAuth
