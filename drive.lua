local Drive = {}

local BASE = "https://www.googleapis.com/drive/v3/files"
local FOLDER_MIME = "application/vnd.google-apps.folder"
local MAX_ITEMS = 512

local function token(value)
  return type(value) == "string" and #value <= 180 and value:match("^[%w_%-]+$") ~= nil
end

function Drive.configured(config)
  return config.auth:configured() and token(config.folder) and Drive.path(config.directory) ~= nil
end

function Drive.path(path)
  if type(path) ~= "string" or #path > 240 or path:sub(1, 1) ~= "/" or
    path:find("//", 1, true) or path:find("%c") or not utf8.len(path) then return nil end
  if path == "/" then return {} end
  if path:sub(-1) == "/" then return nil end
  local segments = {}
  for name in path:gmatch("[^/]+") do
    if name == "." or name == ".." then return nil end
    segments[#segments + 1] = name
  end
  if #segments > 8 then return nil end
  return segments
end

local function quote(name)
  return "'" .. name:gsub("\\", "\\\\"):gsub("'", "\\'") .. "'"
end

local function headers(config, file)
  local result = {}
  local keys = {}
  if token(config.resource_key) then
    keys[#keys + 1] = config.folder .. "/" .. config.resource_key
  end
  if file and token(file.resourceKey) then
    keys[#keys + 1] = file.id .. "/" .. file.resourceKey
  end
  if #keys > 0 then
    result["x-goog-drive-resource-keys"] = table.concat(keys, ",")
  end
  return result
end

local function request(ctx, config, path, query, file, save, callback)
  local url = BASE .. path .. "?" .. ctx.url:query(query)
  if #url > 1024 then return nil, "invalid_response" end
  return config.auth:request(ctx, {
    url = url, method = "GET", headers = headers(config, file),
    save = save,
  }, function(current, res)
    local status = res.status
    if not res.ok or res.err then
      return callback(current, nil, res.err or "io_error")
    end
    if status ~= 200 then
      return callback(current, nil, status == 401 and "reauthorize" or "http_" .. tostring(status))
    end
    if save then
      if not res.saved then return callback(current, nil, "io_error") end
      return callback(current, res.bytes)
    end
    local data = current.json:decode(res.body)
    if type(data) ~= "table" then return callback(current, nil, "invalid_response") end
    return callback(current, data)
  end)
end

function Drive.info(ctx, config, callback)
  return request(ctx, config, "/" .. config.folder, {
    fields = "id,name,parents,mimeType,trashed,resourceKey", supportsAllDrives = true,
  }, nil, nil, function(current, data, err)
    if not data then return callback(current, nil, err) end
    if data.trashed or data.mimeType ~= FOLDER_MIME or not token(data.id) or
      type(data.name) ~= "string" then
      return callback(current, nil, "not_folder")
    end
    return callback(current, data)
  end)
end

function Drive.list(ctx, config, page, callback, directory_name)
  local q = quote(config.folder) .. " in parents and trashed = false"
  if directory_name then
    q = q .. " and mimeType = " .. quote(FOLDER_MIME) .. " and name = " .. quote(directory_name)
  end
  return request(ctx, config, "", {
    q = q,
    fields = "nextPageToken,incompleteSearch,files(id,name,size,mimeType,modifiedTime,md5Checksum,resourceKey,capabilities(canDownload))",
    pageToken = page, pageSize = 50, orderBy = "name_natural", supportsAllDrives = true,
    includeItemsFromAllDrives = true,
  }, nil, nil, function(current, data, err)
    if not data then return callback(current, nil, err) end
    if type(data.files) ~= "table" or data.incompleteSearch then
      return callback(current, nil, "invalid_response")
    end
    return callback(current, data.files, nil, data.nextPageToken)
  end)
end

function Drive.download(ctx, config, file, name, callback)
  if not token(file.id) then return nil, "invalid_response" end
  return request(ctx, config, "/" .. file.id, {
    alt = "media", supportsAllDrives = true,
  }, file, { to = "files", name = name }, callback)
end

function Drive.item(item)
  if type(item) ~= "table" or not token(item.id) or type(item.name) ~= "string" or
    not utf8.len(item.name) then return nil end
  local name = item.name:gsub("%c", " ")
  if #name > 128 then
    local cutoff = utf8.offset(name, 0, 126)
    name = name:sub(1, cutoff - 1) .. "…"
  end
  local date = type(item.modifiedTime) == "string" and #item.modifiedTime <= 40 and
    item.modifiedTime:match("^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:") and item.modifiedTime or nil
  local entry = { id = item.id, name = name, modifiedTime = date, folder = item.mimeType == FOLDER_MIME,
    resourceKey = token(item.resourceKey) and item.resourceKey or nil,
    unsafe_local_name = name ~= item.name or nil }
  local size = math.tointeger(tonumber(item.size) or -1)
  if not entry.folder and size and size >= 0 and
    type(item.md5Checksum) == "string" and #item.md5Checksum == 32 and
    item.md5Checksum:match("^%x+$") and
    (type(item.capabilities) ~= "table" or item.capabilities.canDownload ~= false) then
    entry.size, entry.md5 = size, item.md5Checksum:lower()
  end
  return entry
end

function Drive.child(config, entry)
  return { auth = config.auth, folder = entry.id, resource_key = entry.resourceKey,
    directory = config.directory }
end

Drive.max_items = MAX_ITEMS
return Drive
