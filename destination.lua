local Destination = {}
Destination.name_key = require("filename_case")

Destination.default = "/AppFiles/google-drive"
Destination.stage = "__drive_sync_stage.tmp"
Destination.backup = "__drive_sync_backup.tmp"
Destination.rename_backup = "__drive_sync_source.tmp"
local selection = "download-location.json"
local allowed = { Downloads = true, Documents = true, Public = true }

function Destination.valid_name(name)
  if type(name) ~= "string" or #name == 0 or #name > 128 or
    not utf8.len(name) or name:find('[%c/\\:*?"<>|~]') or
    name:sub(1, 1) == "." or name:sub(-1):match("[. ]") then return false end
  local lower = Destination.name_key(name)
  local stem = lower:match("^[^.]+")
  return not lower:match("^__drive_") and stem ~= "con" and stem ~= "prn" and
    stem ~= "aux" and stem ~= "nul" and not stem:match("^com[1-9]$") and
    not stem:match("^lpt[1-9]$")
end

function Destination.accepts(path, name)
  if not Destination.valid_name(name) then return false end
  if path == Destination.default then return true end
  local prefix = path:match("^/[^/]+/(.+)$")
  return prefix ~= nil and #prefix + 1 + #name <= 255
end

function Destination.open(ctx, path)
  if path == Destination.default then return ctx.files end
  if type(path) ~= "string" or #path > 255 or path:sub(-1) == "/" or path:find("//", 1, true) then
    return nil, "invalid_location"
  end
  local root, prefix = path:match("^/([^/]+)/(.+)$")
  if not allowed[root] then return nil, "invalid_location" end
  local count = 0
  for part in prefix:gmatch("[^/]+") do
    if not Destination.valid_name(part) then return nil, "invalid_location" end
    count = count + 1
  end
  if count > 7 then return nil, "invalid_location" end
  if not ctx.files.folder then return nil, "unsupported_location" end
  local folder, err = ctx.files:folder(root)
  if not folder then return nil, err end
  local fs = { path = path }
  for _, method in ipairs({ "read", "write", "append", "size", "remove" }) do
    fs[method] = function(_, name, ...)
      return folder[method](folder, prefix .. "/" .. name, ...)
    end
  end
  function fs:list()
    local entries, reason = folder:list(prefix)
    if not entries then
      if reason == "not_found" then return {} end
      return nil, reason
    end
    return entries
  end
  return fs
end

function Destination.load(ctx)
  local raw = ctx.storage:read(selection)
  local record = raw and ctx.json:decode(raw)
  local path = type(record) == "table" and record.path
  if path and Destination.open(ctx, path) then return path end
  return Destination.default
end

function Destination.save(ctx, path)
  local fs, err = Destination.open(ctx, path)
  if not fs then return nil, err end
  local entries, list_err = fs:list()
  if not entries then return nil, list_err end
  local raw, json_err = ctx.json:encode({ path = path })
  if not raw then return nil, json_err end
  return ctx.storage:write(selection, raw)
end

Destination.roots = { "Downloads", "Documents", "Public" }

function Destination.browse(ctx, path)
  if path == "/" then
    local roots = {}
    if ctx.files.folder then
      for _, name in ipairs(Destination.roots) do roots[#roots + 1] = { name = name, dir = true } end
    end
    return roots
  end
  local root, subpath = path:match("^/([^/]+)(.*)$")
  if not root or not allowed[root] or not ctx.files.folder then return nil, "invalid_location" end
  local folder, reason = ctx.files:folder(root)
  if not folder then return nil, reason end
  local files, err = folder:list(subpath ~= "" and subpath:sub(2) or nil)
  if not files and err == "not_found" then return {} end
  return files, err
end

function Destination.choose(ctx, parent)
  if parent == "/" then return nil, "invalid_location" end
  local path = parent .. "/google-drive"
  local fs, reason = Destination.open(ctx, path)
  if not fs then return nil, reason end
  local root, subpath = path:match("^/([^/]+)/(.+)$")
  local folder, err = ctx.files:folder(root)
  if not folder then return nil, err end
  local created, create_err = folder:mkdir(subpath)
  if not created then return nil, create_err end
  local saved, save_err = Destination.save(ctx, path)
  if not saved then return nil, save_err end
  return path
end

return Destination
