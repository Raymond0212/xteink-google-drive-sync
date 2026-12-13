-- Run from the Google-Sync root with Lua 5.5: lua .tests/request_deadlines.lua
local OAuth = require("oauth")
local Drive = require("drive")
local Catalog = require("catalog")
local Destination = require("destination")
local Sync = require("sync")

local function filesystem(contents, file_reads)
  local fs = {}
  function fs:size(name)
    local value = contents[name]
    if value == nil then return nil, "not_found" end
    return #value
  end
  function fs:list()
    local entries = {}
    for name, bytes in pairs(contents) do entries[#entries + 1] = { name = name, size = #bytes } end
    return entries
  end
  function fs:read(name, offset, length)
    if contents[name] == nil then return nil, "not_found" end
    if not offset then return contents[name] end
    file_reads.count = file_reads.count + 1
    return contents[name]:sub(offset + 1, offset + length)
  end
  function fs:write(name, bytes) contents[name] = bytes; return true end
  function fs:append(name, bytes) return self:write(name, contents[name] .. bytes) end
  function fs:remove(name) contents[name] = nil; return true end
  function fs:exists(name) return contents[name] ~= nil end
  return fs
end

local function query(params)
  local parts = {}
  for k, v in pairs(params) do parts[#parts + 1] = k .. "=" .. tostring(v) end
  table.sort(parts)
  return table.concat(parts, "&")
end

local function fixture()
  local now, queue, bodies, next_body, active_job = 0, {}, {}, 0
  local f = { wifi_at = 0, plans = {}, requests = {}, logs = {}, files = {}, storage = {},
    file_reads = { count = 0 }, hashes = 0, polls = 0 }
  local ctx = { state = { drive_sync_visited = true }, net = {}, invalidate = function() end }
  f.ctx = ctx
  ctx.clock = { millis = function() return now end,
    now = function() return { valid = true, epoch_sec = 5000 + now // 1000,
      year = 2026, month = 12, day = 9, hour = 12, minute = 0 } end }
  ctx.device = { radios = function()
    f.polls = f.polls + 1
    return { wifi_connected = now >= f.wifi_at }
  end }
  function ctx:after(delay, callback)
    local timer = { at = now + delay, callback = callback }
    function timer:cancel() self.cancelled = true end
    queue[#queue + 1] = timer
    return timer
  end
  function f:pending()
    local n = 0
    for _, timer in ipairs(queue) do if not timer.cancelled and not timer.network then n = n + 1 end end
    return n
  end
  function f:advance(until_ms)
    local callbacks = 0
    while true do
      local first
      for i, timer in ipairs(queue) do
        if timer.at <= until_ms and (not first or timer.at < queue[first].at) then first = i end
      end
      if not first then break end
      local timer = table.remove(queue, first)
      now = timer.at
      if not timer.cancelled then timer.callback(ctx) end
      callbacks = callbacks + 1
      assert(callbacks < 2000, "callback loop")
    end
    now = until_ms
  end
  ctx.json = {
    encode = function(_, value)
      next_body = next_body + 1
      local key = "synthetic-json-" .. next_body
      bodies[key] = value
      return key
    end,
    decode = function(_, key)
      if bodies[key] then return bodies[key] end
      local packed = key:match('^{"version":4,"rows":%[(.*)%]}$')
      if not packed then return nil end
      local rows = {}
      for row in packed:gmatch("[^,]+") do rows[#rows + 1] = assert(bodies[row]) end
      return { version = 4, rows = rows }
    end,
  }
  ctx.log = { info = function(_, line) f.logs[#f.logs + 1] = line end }
  ctx.url = { query = function(_, params) return query(params) end }
  ctx.files = filesystem(f.files, f.file_reads)
  ctx.storage = filesystem(f.storage, f.file_reads)
  ctx.random = { bytes = function(_, n) return ("x"):rep(n) end, uuid = function() return "fixture-account" end }
  ctx.hash = {
    sha256 = function() return "fixture-code-hash" end,
    md5 = function() f.hashes = f.hashes + 1; error("unexpected local MD5") end,
  }
  ctx.hex = { encode = function() return ("c"):rep(64) end }
  ctx.crypto = {
    aes_gcm_encrypt = function(_, _, _, text) return ("t"):rep(16) .. text end,
    aes_gcm_decrypt = function(_, _, _, text) return text:sub(17) end,
  }

  function ctx.net:request(request, callback)
    assert(not active_job, "overlapping host requests")
    local plan = assert(f.plans[#f.requests + 1], "unexpected network request")
    if plan.start_error then return nil, plan.start_error end
    local job = { request = request, started = now, authorization = request.headers.authorization, callback = callback }
    f.requests[#f.requests + 1], active_job = job, job
    local function complete(response, bytes)
      active_job = nil
      job.finished = now
      if bytes then assert(ctx.files:write(request.save.name, bytes)) end
      callback(ctx, response)
    end
    local elapsed = plan.delay or math.huge
    local deadline = request.timeout_ms
    local event = ctx:after(math.min(elapsed, deadline), function()
      if elapsed >= deadline then
        return complete({ ok = false, err = now >= f.wifi_at and "timeout" or "no_network" })
      end
      if plan.err then return complete({ ok = false, err = plan.err }) end
      local status = plan.status or 200
      local bytes = plan.bytes
      local body = plan.body and ctx.json:encode(plan.body) or ""
      return complete({ ok = true, status = status, headers = {}, body = body,
        saved = bytes ~= nil, bytes = plan.reported_bytes or (bytes and #bytes) or #body }, bytes)
    end)
    event.network = true
    function job:cancel()
      if active_job ~= self then return end
      active_job = nil
      self.cancelled_at = now
      event:cancel()
      -- Deliberately invoke a stale callback during cancel and once more later.
      callback(ctx, { ok = false, err = "io_error" })
    end
    return job
  end
  return f
end

local function account(expires, code)
  local auth = OAuth.new("fixture-client.apps.googleusercontent.com", "fixture-secret", code)
  if not code then
    auth.record = { client_id = "fixture-client.apps.googleusercontent.com", access_token = "fixture-access",
      refresh_token = "fixture-refresh", cache_id = "fixture-account", code_id = ("a"):rep(64),
      expires_at = expires or 10000 }
  end
  return auth
end

local function config(auth, directory)
  return { auth = auth, folder = "root", directory = directory or "/" }
end

local function result()
  local out = { count = 0 }
  return out, function(ctx, data, err)
    out.count, out.data, out.err, out.at = out.count + 1, data, err, ctx.clock:millis()
  end
end

local token_response = { access_token = "fake-renewed", refresh_token = "fake-rotated",
  token_type = "Bearer", expires_in = 3600 }
local folder_mime = "application/vnd.google-apps.folder"
local root = { id = "root", name = "My Drive", mimeType = folder_mime }
local file_a = { id = "a", name = "a.txt", md5 = ("a"):rep(32), size = 4 }
local file_b = { id = "b", name = "b.txt", md5 = ("b"):rep(32), size = 5 }
local function cached_storage(f, file, bytes)
  local path = Destination.default
  f.files[file.name] = bytes
  f.storage["sync-manifest.json"] = f.ctx.json:encode({ version = 3,
    paths = { [path] = { entries = { [file.id] = file } } } })
end

local cases = {}
local function test(name, body) cases[#cases + 1] = { name, body } end

test("cold Wi-Fi at 9 seconds leaves a fresh short deadline for metadata", function()
  local f, auth = fixture(), account()
  f.wifi_at = 9000
  f.plans = { { delay = 16500, body = root } }
  local out, done = result()
  assert(Drive.info(f.ctx, config(auth), done))
  f:advance(8000)
  assert(out.count == 0, "old 8-second cutoff fired during Wi-Fi setup")
  f:advance(16500)
  assert(out.count == 1 and out.data.id == "root" and out.at == 16500)
  assert(f.requests[1].request.timeout_ms == 60000 and f:pending() == 0)
end)

test("never connecting cancels at 30 seconds with no_network", function()
  local f = fixture()
  f.wifi_at, f.plans = math.huge, { {} }
  local out, done = result()
  assert(Drive.info(f.ctx, config(account()), done))
  f:advance(29999)
  assert(out.count == 0)
  f:advance(30000)
  assert(out.count == 1 and out.err == "no_network" and out.at == 30000)
  assert(f.requests[1].cancelled_at == 30000 and f:pending() == 0)
  f.requests[1].callback(f.ctx, { ok = true, status = 401 })
  f:advance(61000)
  assert(out.count == 1 and #f.requests == 1)
end)

test("HTTP stalls for 8 seconds after the next 250 ms Wi-Fi observation", function()
  local f = fixture()
  f.wifi_at, f.plans = 9101, { {} }
  local out, done = result()
  assert(Drive.info(f.ctx, config(account()), done))
  f:advance(17249)
  assert(out.count == 0)
  f:advance(17250)
  assert(out.count == 1 and out.err == "timeout" and f.requests[1].cancelled_at == 17250)
  assert(f:pending() == 0)
  local logs = table.concat(f.logs, "\n")
  assert(logs:find("wifi_connected ms=9250", 1, true))
  assert(logs:find("http_deadline result=timeout ms=17250", 1, true))
  assert(not logs:find("fixture-access", 1, true) and not logs:find("googleapis", 1, true))
end)

test("warm Wi-Fi starts the short deadline immediately", function()
  local f = fixture()
  f.plans = { {} }
  local out, done = result()
  assert(Drive.info(f.ctx, config(account()), done))
  f:advance(7999)
  assert(out.count == 0)
  f:advance(8000)
  assert(out.count == 1 and out.err == "timeout" and out.at == 8000 and f.polls == 1)
end)

test("an earlier host error wins regardless of Wi-Fi state", function()
  local f = fixture()
  f.wifi_at, f.plans = math.huge, { { delay = 750, err = "io_error" } }
  local out, done = result()
  assert(Drive.info(f.ctx, config(account()), done))
  f:advance(30000)
  assert(out.count == 1 and out.err == "io_error" and out.at == 750)
  assert(not f.requests[1].cancelled_at and f:pending() == 0)
end)

test("a start error is returned without leaving a timer", function()
  local f = fixture()
  f.plans = { { start_error = "busy" } }
  local out, done = result()
  local job, err = Drive.info(f.ctx, config(account()), done)
  assert(not job and err == "busy" and out.count == 0 and f:pending() == 0)
end)

test("authorization code exchange survives cold Wi-Fi and persists tokens", function()
  local f, auth = fixture(), account(nil, "fake-code")
  f.wifi_at, f.plans = 10000, { { delay = 16500, body = token_response } }
  auth:load(f.ctx)
  local out, done = result()
  assert(auth:reconnect(f.ctx, done))
  f:advance(18000)
  assert(out.count == 1 and out.data == true and out.at == 16500)
  assert(f.requests[1].request.body:find("grant_type=authorization_code", 1, true))
  assert(f.storage["oauth.v2.bin"] and auth.record.refresh_token == "fake-rotated")
end)

test("a refresh before expiry and Drive GET have independent deadlines", function()
  local f, auth = fixture(), account(5030)
  f.wifi_at = 10000
  f.plans = { { delay = 17500, body = token_response }, { delay = 7900, body = root } }
  local out, done = result()
  assert(Drive.info(f.ctx, config(auth), done))
  f:advance(26000)
  assert(out.count == 1 and out.data.id == "root")
  assert(#f.requests == 2 and f.requests[1].request.body:find("grant_type=refresh_token", 1, true))
  assert(f.requests[2].authorization == "Bearer fake-renewed" and f.storage["oauth.v2.bin"])
  assert(f:pending() == 0)
end)

for _, status in ipairs({ 200, 401 }) do
  test("401 refreshes once and the retry ends at HTTP " .. status, function()
    local f, auth = fixture(), account()
    f.plans = { { delay = 7900, status = 401 }, { delay = 7900, body = token_response },
      { delay = 7900, status = status, body = root } }
    local out, done = result()
    assert(Drive.info(f.ctx, config(auth), done))
    f:advance(25000)
    assert(out.count == 1 and #f.requests == 3 and out.at == 23702)
    assert(f.requests[2].request.body:find("grant_type=refresh_token", 1, true))
    assert(f.requests[3].authorization == "Bearer fake-renewed")
    assert(status == 200 and out.data.id == "root" or status == 401 and out.err == "reauthorize")
  end)
end

test("folder lookup and catalog pagination each get a fresh deadline", function()
  local f = fixture()
  f.wifi_at = 10000
  f.plans = { { delay = 17500, body = root },
    { delay = 7900, body = { files = { { id = "books", name = "Books", mimeType = folder_mime } } } },
    { delay = 7900, body = { files = {}, nextPageToken = "second" } },
    { delay = 7900, body = { files = { { id = "a", name = "a.txt", size = "4", md5Checksum = file_a.md5 } } } } }
  local catalog = Catalog.new(config(account(), "/Books"))
  local out, done = result()
  catalog:fetch(f.ctx, "full", done)
  f:advance(45000)
  assert(out.count == 1 and out.data == true and #f.requests == 4)
  assert(catalog.rows[1].id == "a" and catalog.parent.folder == "books")
  assert(f.requests[2].request.url:find("name = 'Books'", 1, true))
  assert(f.requests[4].request.url:find("pageToken=second", 1, true))
end)

for _, phase in ipairs({
  { name = "Wi-Fi poll", wifi = math.huge, at = 301, requests = 1, plans = { {} } },
  { name = "short HTTP", wifi = 0, at = 7999, requests = 1, plans = { {} } },
  { name = "401 to refresh gap", wifi = 0, at = 100, requests = 1, plans = { { delay = 100, status = 401 } } },
  { name = "active refresh", wifi = 0, at = 150, requests = 2, plans = { { delay = 100, status = 401 }, {} } },
  { name = "refresh to retry gap", wifi = 0, at = 201, requests = 2,
    plans = { { delay = 100, status = 401 }, { delay = 100, body = token_response } } },
  { name = "active retry", wifi = 0, at = 250, requests = 3,
    plans = { { delay = 100, status = 401 }, { delay = 100, body = token_response }, {} } },
}) do
  test("cancellation stops " .. phase.name .. " and ignores late callbacks", function()
    local f = fixture()
    f.wifi_at, f.plans = phase.wifi, phase.plans
    local out, done = result()
    local job = assert(Drive.info(f.ctx, config(account()), done))
    f:advance(phase.at)
    assert(#f.requests == phase.requests)
    job:cancel()
    job:cancel()
    assert(f:pending() == 0, "cancellation left a Lua timer pending")
    f.requests[#f.requests].callback(f.ctx, { ok = true, status = 401 })
    f:advance(65000)
    assert(out.count == 0 and #f.requests == phase.requests)
  end)
end

test("Halt cancels the catalog transition before the next page", function()
  local f = fixture()
  f.plans = { { delay = 100, body = root }, { delay = 100, body = { files = {}, nextPageToken = "second" } } }
  local catalog = Catalog.new(config(account()))
  local out, done = result()
  catalog:fetch(f.ctx, "full", done)
  f:advance(201)
  assert(#f.requests == 2)
  catalog:cancel()
  assert(f:pending() == 0, "Halt left a pagination timer pending")
  f:advance(65000)
  assert(out.count == 0 and #f.requests == 2)
end)

local function sync_start(f, files, mode)
  local sync = Sync.new()
  sync:load(f.ctx)
  sync:start(f.ctx, Destination.default, config(account()), files, mode, mode == "single" and files[1] or nil)
  return sync
end

test("a slow single download installs without a Lua timer or Wi-Fi polling", function()
  local f = fixture()
  f.wifi_at, f.plans = 9500, { { delay = 19000, bytes = "book" } }
  local sync = sync_start(f, { file_a }, "single")
  f:advance(8002)
  local job = f.requests[1]
  assert(job.request.save.name == Destination.stage and job.request.timeout_ms == 60000)
  assert(f:pending() == 0 and f.polls == 0 and sync.phase == "downloading")
  f:advance(20000)
  assert(sync.phase == "complete" and f.files[file_a.name] == "book" and not sync.pending)
  assert(sync:records(Destination.default).entries.a.md5 == file_a.md5)
end)

test("queued downloads each get 60 seconds with 500 ms after commit", function()
  local f = fixture()
  f.plans = { { delay = 35000, bytes = "book" }, { delay = 35000, bytes = "books" } }
  local sync = sync_start(f, { file_a, file_b }, "bulk")
  local first_commit
  sync.on_files = function(ctx)
    if not first_commit and sync:records(Destination.default).entries.a then first_commit = ctx.clock:millis() end
  end
  f:advance(75000)
  assert(sync.phase == "complete" and #f.requests == 2 and f.hashes == 0)
  assert(f.requests[2].started == first_commit + 500)
  assert(f.requests[2].request.timeout_ms == 60000 and f.files[file_b.name] == "books")
end)

test("a download's 401 uses a short refresh and gets a new 60-second download", function()
  local f = fixture()
  f.plans = { { delay = 35000, status = 401 }, { delay = 7900, body = token_response },
    { delay = 35000, bytes = "book" } }
  local sync = sync_start(f, { file_a }, "single")
  f:advance(80000)
  assert(sync.phase == "complete" and f.files[file_a.name] == "book" and #f.requests == 3)
  assert(f.requests[1].request.save and not f.requests[2].request.save and f.requests[3].request.save)
  assert(f.requests[3].request.timeout_ms == 60000 and f.requests[3].authorization == "Bearer fake-renewed")
  assert(f.polls == 1 and f:pending() == 0)
end)

test("Halt cancels the queued download timer", function()
  local f = fixture()
  f.plans = { { delay = 100, bytes = "book" } }
  local sync = sync_start(f, { file_a, file_b }, "bulk")
  f:advance(140)
  assert(sync.phase == "checking" and f.files[file_a.name] == "book")
  sync:cancel(f.ctx)
  assert(f:pending() == 0, "Halt left the queue gap timer pending")
  f:advance(65000)
  assert(sync.phase == "cancelled" and #f.requests == 1 and not f.files[file_b.name])
end)

for _, example in ipairs({
  { name = "host timeout at 60 seconds", plan = {}, err = "timeout" },
  { name = "incorrect reported byte count", plan = { delay = 100, bytes = "book", reported_bytes = 3 }, err = "download_size" },
  { name = "incorrect staged byte count", plan = { delay = 100, bytes = "bad", reported_bytes = 4 }, err = "download_size" },
  { name = "host save error", plan = { delay = 100, err = "io_error" }, err = "io_error" },
}) do
  test(example.name .. " preserves the old file and persisted manifest", function()
    local f = fixture()
    local old = { id = "a", name = "a.txt", md5 = ("d"):rep(32), size = 4 }
    cached_storage(f, old, "old!")
    f.plans = { example.plan }
    local sync = sync_start(f, { file_a }, "single")
    f:advance(110)
    local job = f.requests[1]
    if example.err == "timeout" then
      f:advance(job.started + 59999)
      assert(sync.phase == "downloading")
      f:advance(job.started + 60000)
      assert(job.finished == job.started + 60000)
    end
    assert(sync.phase == "error" and sync.err == example.err and not sync.pending)
    assert(f.files[file_a.name] == "old!" and f.files[Destination.stage] == nil)
    local reopened = Sync.new()
    reopened:load(f.ctx)
    assert(reopened:records(Destination.default).entries.a.md5 == old.md5)
  end)
end

test("Halt during file transfer ignores late success and preserves prior data", function()
  local f = fixture()
  local old = { id = "a", name = "a.txt", md5 = ("d"):rep(32), size = 4 }
  cached_storage(f, old, "old!")
  f.plans = { { delay = 19000, bytes = "book" } }
  local sync = sync_start(f, { file_a }, "single")
  f:advance(10000)
  sync:cancel(f.ctx)
  f.requests[1].callback(f.ctx, { ok = true, status = 200, saved = true, bytes = 4 })
  f:advance(62000)
  assert(sync.phase == "cancelled" and f.files[file_a.name] == "old!" and not sync.pending)
end)

test("interrupted install resumes from the staged file and durable journal", function()
  local f = fixture()
  local old = { id = "a", name = "a.txt", md5 = ("d"):rep(32), size = 4 }
  cached_storage(f, old, "old!")
  f.plans = { { delay = 100, bytes = "book" } }
  local write = f.ctx.files.write
  function f.ctx.files:write(name, bytes)
    if name ~= file_a.name then return write(self, name, bytes) end
    write(self, name, bytes:sub(1, 2))
    return nil, "io_error"
  end
  local sync = sync_start(f, { file_a }, "single")
  f:advance(150)
  assert(sync.phase == "error" and sync.pending and f.files[file_a.name] == "bo")
  assert(f.files[Destination.stage] == "book" and f.files[Destination.backup] == "old!")
  f.ctx.files.write = write
  local reopened, out, done = Sync.new(), result()
  reopened:load(f.ctx)
  assert(reopened.pending and not reopened.load_error)
  reopened:initialize(f.ctx, Destination.default, done)
  f:advance(300)
  assert(out.count == 1 and out.err == nil)
  assert(not reopened.pending and f.files[file_a.name] == "book")
  assert(reopened:records(Destination.default).entries.a.md5 == file_a.md5 and #f.requests == 1)
end)

local function launch_app(f, locale, configure)
  local strings = {}
  for line in io.lines("lang/" .. locale .. ".tsv") do
    local key, value = line:match("^([^#%s]+)\t(.*)$")
    if key then strings[key] = value:gsub("\\n", "\n") end
  end
  local function translation(_, key, params)
    return (assert(strings[key], "missing translation " .. key):gsub("{([%w_]+)}", function(name)
      return tostring(assert(params and params[name], name))
    end))
  end
  f.ctx.i18n = { locale = locale, t = translation }
  f.ctx.input = { pointer = f.pointer == true }
  local ui = { focus = function() end, end_frame = function() end }
  function ui:begin_frame() f.popup = nil end
  function ui:handle_event(event) return event.id, event.action or "activate", event.value end
  function ui:column(_, layout) f.layout = layout end
  function ui:stack(_, layout) f.popup = layout end
  f.ctx.ui = { create = function() return ui end }
  local function font(n)
    return { line_height = n + 2, measure = function(_, text) return utf8.len(text) * n // 2 end,
      layout = function() return {}, n + 2 end }
  end
  f.ctx.fonts = { small = font(20), medium = font(24), large = font(30), size = function(_, n) return font(n) end }
  f.ctx.package = { image = function() return {} end }
  f.ctx.qr = { encode = function() return { width = 352, height = 352 } end }
  local g = { clear = function() end, size = function() return 480, f.screen_height or 800 end }
  local source_file = assert(io.open("index.lua", "r"))
  local source = source_file:read("a")
  source_file:close()
  if configure then
    local values = { CLIENT_ID = "fixture-client.apps.googleusercontent.com", CLIENT_SECRET = "fake-client",
      AUTHORIZATION_CODE = configure == "saved" and "" or "fake-code", DRIVE_PATH = f.drive_path or "/" }
    source = source:gsub("__APP_CONFIG_(%u[%u_]+)__", values)
  end
  local app = setmetatable({}, { __index = _G })
  assert(load(source, "@index.lua", "t", app))()
  app.on_load(f.ctx)
  local function find(layout, id)
    if not layout then return nil end
    if layout.id == id then return layout end
    for _, child in ipairs(layout.children or {}) do
      local control = find(child, id)
      if control then return control end
    end
  end
  function f:control(id)
    app.on_draw(self.ctx, g)
    return find(self.popup, id) or find(self.layout, id)
  end
  function f:activate(id, action, value)
    local control = self:control(id)
    assert(control and control.enabled ~= false, "control unavailable: " .. id)
    app.on_input(self.ctx, { id = id, action = action, value = value })
  end
  return strings
end

local function saved_session(f, rows)
  local record = f.ctx.json:encode(account().record)
  f.storage["oauth-key.v1.bin"] = ("k"):rep(32)
  f.storage["oauth.v2.bin"] = "XDOAUTH3" .. ("i"):rep(12) .. ("t"):rep(16) .. record
  if rows then
    f.storage["drive-catalog.json"] = f.ctx.json:encode({ version = 2, source = "fixture-account\n/",
      rows = rows, chain = { { id = "root" } } })
  end
end

local function remote(file)
  return { id = file.id, name = file.name, md5Checksum = file.md5, size = file.size }
end

test("visible file actions select and delete a saved copy on a key device", function()
  local f = fixture()
  cached_storage(f, file_a, "book")
  saved_session(f, { file_a, file_b })
  local strings = launch_app(f, "en", "saved")
  assert(f:control("input_hint").text == strings["hint.files.keys"])
  f:advance(40)
  f:activate("file_filter", "change", 2)
  assert(f:control("files").count == 1)
  f:activate("file_actions")
  assert(f:control("files").count == 1)
  f:activate("files", "activate", 1)
  assert(f:control("confirm_note").text == file_a.name)
  f:activate("confirm_yes")
  assert(f.files[file_a.name] == "book")
  f:activate("confirm_yes")
  f:advance(120)
  assert(not f.files[file_a.name] and #f.requests == 0)
end)

test("first launch shows reauthorization with built-in fonts for startup text", function()
  for _, locale in ipairs({ "en", "zh" }) do
    local f = fixture()
    f.ctx.state.drive_sync_visited = nil
    f.pointer = locale == "zh"
    local strings = launch_app(f, locale, "saved")
    assert(f:control("confirm_note").text == strings["error.oauth_code_required"])
    assert(f:control("confirm_yes").text == strings["settings.reauth"])
    assert(f:control("confirm_title").font == f.ctx.fonts.large, "startup title uses a TTF font")
    assert(f:control("confirm_note").font == f.ctx.fonts.medium)
    assert(f:control("confirm_yes").font == f.ctx.fonts.medium)
    f:activate("confirm_yes")
    assert(f:control("auth_title").font == f.ctx.fonts.large)
    assert(f:control("oauth_code").font == f.ctx.fonts.medium)
    assert(not f:control("retry_connection") and #f.requests == 0)
  end
end)

test("an invalid configured Drive path is reported at launch", function()
  local f = fixture()
  f.drive_path, f.pointer = "asdasd", true
  local strings = launch_app(f, "en", "saved")
  assert(f:control("confirm_note").text == strings["error.invalid_drive_path"])
  assert(f:control("input_hint").text == strings["hint.files.touch"])
  f:advance(40)
  f:activate("confirm_yes")
  assert(f:control("drive_path_error") and not f:control("bulk").enabled and #f.requests == 0)
end)

test("Files fills the viewport while leaving room for the pager", function()
  local f, rows = fixture(), {}
  for i = 1, 13 do rows[i] = { id = "file-" .. i, name = "Book " .. i .. ".epub" } end
  saved_session(f, rows)
  launch_app(f, "en", "saved")
  local list = f:control("files")
  assert(list.h // list.row_h == 6, "expected six complete rows on an 800-pixel display")
  assert(f:control("files_page").pages == 3)
  f:activate("files_page", "change", 2)
  assert(f:control("files").page == 2)

  f.screen_height = 640
  list = f:control("files")
  assert(list.h // list.row_h == 4 and f:control("files_page").pages == 4)
  assert(#f.requests == 0)
end)

test("Files hides the pager while keeping file actions when all rows fit", function()
  local f, rows = fixture(), {}
  for i = 1, 6 do rows[i] = { id = "file-" .. i, name = "Book " .. i .. ".epub" } end
  saved_session(f, rows)
  launch_app(f, "zh", "saved")
  local list = f:control("files")
  assert(list.h // list.row_h == 6 and f:control("files_page") == nil and f:control("file_actions"))
end)

test("a retryable refresh failure offers a retry that runs the original refresh", function()
  local f = fixture()
  saved_session(f, { file_a })
  local strings = launch_app(f, "en", "saved")
  assert(f:control("files"))
  f:advance(40)
  f.plans = { { delay = 5, err = "no_network" }, { delay = 5, body = root },
    { delay = 5, body = { files = { remote(file_b) } } } }
  f:activate("sync_catalog")
  f:advance(100)
  assert(f:control("confirm_yes").text == strings["common.retry"])
  f:activate("confirm_yes")
  f:advance(160)
  assert(f:control("confirm_title").text == strings["result.catalog_loaded"] and #f.requests == 3)
end)

test("cache reset keeps synced files, the manifest and authorization", function()
  local f = fixture()
  cached_storage(f, file_a, "book")
  saved_session(f, { file_a })
  f.files["__drive_read_deadbeef.epub"] = "reader copy"
  f.files["__drive_read_cafe.epub"] = "untracked file"
  f.files["unmanaged.txt"] = "keep"
  f.storage["reader-cache.json"] = f.ctx.json:encode({ name = "__drive_read_deadbeef.epub" })
  local strings = launch_app(f, "en", "saved")
  assert(f:control("files"))
  f:advance(40)
  f:activate("tabs", "change", 2)
  assert(f:control("used_files").text == strings["settings.used_files"]:gsub("{count}", "1"):gsub("{limit}", "300"))
  f:activate("clear_cache")
  assert(f.storage["drive-catalog.json"] and f.files["__drive_read_deadbeef.epub"])
  f:activate("confirm_yes")
  assert(f:control("confirm_title").text == strings["result.cache_cleared"])
  assert(not f.storage["drive-catalog.json"] and not f.storage["reader-cache.json"] and
    not f.files["__drive_read_deadbeef.epub"])
  assert(f.files[file_a.name] == "book" and f.files["unmanaged.txt"] == "keep" and
    f.files["__drive_read_cafe.epub"] == "untracked file" and
    f.storage["sync-manifest.json"] and f.storage["oauth.v2.bin"] and #f.requests == 0)
end)

test("an oversized Drive file explains the device limit without a network request", function()
  local f = fixture()
  local row = { id = "large", name = "Large.epub", size = 8388609, md5 = ("b"):rep(32) }
  saved_session(f, { row })
  local strings = launch_app(f, "en", "saved")
  assert(f:control("files"))
  f:advance(40)
  f:activate("files", "activate", 1)
  assert(f:control("confirm_note").text == strings["files.too_large"] and #f.requests == 0)
end)

test("disconnect removes saved credentials and blocks reuse of the configured code after relaunch", function()
  local f = fixture()
  cached_storage(f, file_a, "book")
  saved_session(f, { file_a })
  local strings = launch_app(f, "zh", true)
  assert(f:control("files"))
  f:advance(40)
  f:activate("tabs", "change", 2)
  f:activate("disconnect")
  assert(f.storage["oauth.v2.bin"]:find("^XDOAUTH3"))
  f:activate("confirm_yes")
  assert(f:control("confirm_title").text == strings["result.disconnected"])
  assert(not f.storage["oauth.v2.bin"]:find("^XDOAUTH3") and f.files[file_a.name] == "book")
  launch_app(f, "zh", true)
  assert(f:control("reauth"))
  f:advance(90)
  f:activate("reauth")
  assert(f:control("qr_notice").text == strings["error.reauthorize"])
  assert(not f:control("retry_connection") and #f.requests == 0)
end)

test("returning launch stays offline and header Sync scans locally before fetching all Drive pages", function()
  local f = fixture()
  cached_storage(f, file_a, "book")
  saved_session(f, { file_a })
  local strings = launch_app(f, "en", "saved")
  assert(f:control("files").count == 1)
  assert(f:control("sync_catalog").enabled, "Sync disabled on clean first frame")
  assert(f:pending() == 0, "clean startup scheduled an idle redraw")
  f:advance(40)
  assert(#f.requests == 0 and f.polls == 0)
  local scans, list = 0, f.ctx.files.list
  function f.ctx.files:list()
    scans = scans + 1
    return list(self)
  end
  local request = f.ctx.net.request
  function f.ctx.net:request(...)
    assert(scans > 0, "Drive requested before the local scan")
    return request(self, ...)
  end
  f.plans = { { delay = 5, body = root },
    { delay = 5, body = { files = { remote(file_a) }, nextPageToken = "second" } },
    { delay = 5, body = { files = { remote(file_b) } } } }
  f:activate("sync_catalog")
  f:advance(120)
  assert(f:control("confirm_title").text == strings["result.catalog_loaded"])
  local note = f:control("confirm_note").text
  assert(note:find(strings["result.present.one"]:gsub("{n}", "1"), 1, true))
  assert(note:find(strings["result.missing.one"]:gsub("{n}", "1"), 1, true))
  assert(f:control("files").count == 2 and scans >= 2)
  for _, job in ipairs(f.requests) do assert(job.request.save == nil) end
  assert(#f.requests == 3 and f.hashes == 0 and f.file_reads.count == 0)
  f:activate("confirm_cancel")
  f:activate("tabs", "change", 2)
  assert(not f:control("load_catalog") and f:control("bulk"))
end)

test("header Sync loads the first Drive list and preserves it on refresh error or Halt", function()
  local f = fixture()
  saved_session(f)
  local strings = launch_app(f, "en", "saved")
  assert(f:control("empty").text == strings["files.no_catalog"] and not f:control("load_catalog"))
  f:advance(40)
  f.plans = { { delay = 5, body = root }, { delay = 5, body = { files = { remote(file_b) } } },
    { delay = 5, status = 403 }, { delay = 100, body = root } }
  f:activate("sync_catalog")
  f:advance(80)
  assert(f:control("files").count == 1)
  f:activate("confirm_cancel")
  local saved = f.storage["drive-catalog.json"]
  f:activate("sync_catalog")
  f:advance(120)
  assert(f:control("confirm_note").text == strings["error.http_403"] and f:control("files").count == 1)
  f:activate("confirm_cancel")
  f:activate("sync_catalog")
  f:activate("halt")
  f:advance(300)
  assert(f:control("confirm_title").text == strings["result.cancelled"] and f:control("files").count == 1)
  assert(#f.requests == 4 and f.storage["drive-catalog.json"] == saved)
end)

test("a failed startup scan keeps Sync disabled until the local retry finishes", function()
  local f = fixture()
  saved_session(f, { file_a })
  local list = f.ctx.files.list
  function f.ctx.files:list() return nil, "io_error" end
  launch_app(f, "zh", "saved")
  assert(f:control("sync_catalog").enabled == false)
  f.ctx.files.list = list
  f:advance(40)
  assert(f:control("sync_catalog").enabled and #f.requests == 0)
end)

test("a failed local scan prevents Drive requests", function()
  local f = fixture()
  saved_session(f, { file_a })
  local strings = launch_app(f, "en", "saved")
  assert(f:control("files"))
  f:advance(40)
  function f.ctx.files:list() return nil, "io_error" end
  f:activate("sync_catalog")
  assert(f:control("confirm_note").text == strings["error.io_error"])
  assert(#f.requests == 0)
end)

test("a saved row fills its background even without keyboard focus", function()
  local f = fixture()
  cached_storage(f, file_a, "book")
  saved_session(f, { file_a, file_b })
  launch_app(f, "en", "saved")
  local list = f:control("files")
  local r = { x = 16, y = 160, w = 448, h = list.row_h }
  local patterns, fills = 0, 0
  local g = { text_box = function() end }
  function g:pattern(_, _, w, h, opts)
    assert(w == r.w and h >= r.h - 8 and opts.kind == "dot" and opts.density > 0)
    patterns = patterns + 1
  end
  function g:rect(_, _, w, h, opts)
    if opts.fill and opts.color == 15 and w == r.w and h >= r.h - 8 then fills = fills + 1 end
  end
  list.draw(g, r, 1, {})
  assert(patterns == 1 and fills == 0, "saved row has no full-width pattern")
  list.draw(g, r, 2, {})
  assert(patterns == 1 and fills == 0, "an unsaved row received the saved row fill")
  list.draw(g, r, 1, { focused = true })
  assert(fills == 1, "keyboard focus removed the saved row fill")
  g.pattern = nil
  list.draw(g, r, 1, {})
  assert(fills == 2, "a host without patterns lost the saved row fill")
end)

test("touch omits the file actions button while a tap opens and a hold offers deletion", function()
  local f = fixture()
  f.pointer = true
  cached_storage(f, file_a, "book")
  saved_session(f, { file_a, file_b })
  local opens = 0
  f.ctx.system = { can_open = function(_, target, opts) return target == "file" and opts.name == file_a.name end,
    open = function(_, target, opts)
      assert(target == "file" and opts.name == file_a.name)
      opens = opens + 1
      return true
    end }
  local strings = launch_app(f, "en", "saved")
  assert(f:control("files") and not f:control("file_actions"), "touch should use the row gesture")
  f:advance(40)
  f:activate("files", "activate", 1)
  assert(opens == 1 and not f:control("confirm_title") and #f.requests == 0)
  f:activate("files", "long_press", 1)
  assert(opens == 1 and f:control("confirm_title").text == strings["confirm.file_menu"])
  assert(f:control("confirm_yes").text == strings["confirm.delete"] and not f:control("open_saved"))
  f:activate("confirm_yes")
  assert(f:control("confirm_title").text == strings["confirm.delete_title"] and f.files[file_a.name] == "book")
  f:activate("confirm_yes")
  f:advance(120)
  assert(f:control("confirm_title").text == strings["result.deleted"] and not f.files[file_a.name])
  assert(opens == 1 and #f.requests == 0)
end)

test("catalog refresh changes a saved row tap to an explicit update confirmation", function()
  local f = fixture()
  cached_storage(f, file_a, "book")
  saved_session(f, { file_a })
  local strings = launch_app(f, "en", "saved")
  assert(f:control("files"))
  f:advance(40)
  local updated = { id = file_a.id, name = file_a.name, size = 5, md5 = ("d"):rep(32) }
  f.plans = { { delay = 5, body = root }, { delay = 5, body = { files = { remote(updated) } } } }
  f:activate("sync_catalog")
  f:advance(120)
  f:activate("confirm_cancel")
  f:activate("files", "activate", 1)
  assert(f:control("confirm_title").text == strings["confirm.replace_title"])
  assert(f:control("confirm_yes").text == strings["confirm.update_file"])
  assert(f:control("confirm_note").text == strings["confirm.replace_body"]:gsub("{name}", file_a.name))
  f:activate("confirm_cancel")
  f:activate("files", "long_press", 1)
  assert(f:control("confirm_yes").text == strings["confirm.delete"] and not f:control("open_saved"))
  assert(#f.requests == 2 and f.files[file_a.name] == "book")
end)

test("rows without a local copy have no long-press menu", function()
  local f = fixture()
  saved_session(f, { file_a, { id = "folder", name = "Subfolder", folder = true },
    { id = "unsupported", name = "Cloud document" } })
  local strings = launch_app(f, "en", "saved")
  assert(f:control("files"))
  f:advance(40)
  for row = 1, 3 do
    f:activate("files", "long_press", row)
    assert(not f:control("confirm_title"))
  end
  f:activate("files", "activate", 1)
  assert(f:control("confirm_title").text == strings["confirm.download_title"])
  assert(f:control("confirm_yes").text == strings["confirm.download_file"])
  f:activate("confirm_cancel")
  f:activate("files", "activate", 2)
  assert(f:control("confirm_note").text == strings["files.folder_notice"])
  f:activate("confirm_cancel")
  f:activate("files", "activate", 3)
  assert(f:control("confirm_note").text == strings["files.unavailable_notice"] and #f.requests == 0)
end)

for _, locale in ipairs({ "en", "zh" }) do
  test("successful single download uses a plain confirmation in " .. locale, function()
    local f = fixture()
    saved_session(f, { file_a })
    local strings = launch_app(f, locale, "saved")
    assert(f:control("files"))
    f:advance(40)
    f.plans = { { delay = 5, body = root }, { delay = 5, body = { files = { remote(file_a) } } },
      { delay = 55000, bytes = "book" } }
    f:activate("files", "activate", 1)
    f:activate("confirm_yes")
    f:advance(60000)
    assert(f.files[file_a.name] == "book" and f.requests[3].request.timeout_ms == 60000)
    assert(f:control("confirm_title").text == strings["result.downloaded"])
    assert(not f:control("confirm_note"))
  end)
end

for _, locale in ipairs({ "en", "zh" }) do
  test("true app controls show Wi-Fi, retry, timeout and Halt messages in " .. locale, function()
    local f = fixture()
    f.ctx.state.drive_sync_visited = nil
    f.wifi_at, f.plans = math.huge, { {}, {}, { delay = 100, body = token_response }, {} }
    local strings = launch_app(f, locale, true)
    assert(f:control("retry_connection").text == strings["auth.retry"])
    f:advance(10)
    f:activate("retry_connection")
    f:advance(30010)
    assert(f:control("qr_notice").text == strings["error.no_network"])
    f.wifi_at = 30510
    f:activate("retry_connection")
    f:advance(38510)
    assert(f:control("qr_notice").text == strings["error.timeout"])
    f:activate("retry_connection")
    f:advance(38700)
    assert(#f.requests == 4)
    f:activate("halt")
    assert(f:control("confirm_title").text == strings["result.cancelled"])
    assert(f:pending() == 0 and f.requests[4].cancelled_at == 38700)
  end)
end

local failed = 0
for _, case in ipairs(cases) do
  local ok, err = pcall(case[2])
  print((ok and "PASS " or "FAIL ") .. case[1] .. (ok and "" or " — " .. tostring(err)))
  if not ok then failed = failed + 1 end
end
print(string.format("%d/%d passed", #cases - failed, #cases))
os.exit(failed == 0 and 0 or 1)
