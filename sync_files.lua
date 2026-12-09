local Destination = require("destination")

local CHUNK = 32768

local function checked_size(fs, name)
  local size, err = fs:size(name)
  if size == nil and err ~= "not_found" then return nil, err or "io_error" end
  return size
end

local function stream(ctx, fs, name, size, active, step, done)
  local offset = 0
  local function next_chunk(current)
    if not active() then return end
    if offset == size then return done(current, true) end
    local length = math.min(CHUNK, size - offset)
    local bytes, err = fs:read(name, offset, length)
    if not bytes or #bytes ~= length then return done(current, nil, err or "file_changed") end
    local ok, reason = step(bytes, offset)
    if not ok then return done(current, nil, reason) end
    offset = offset + length
    current:after(1, next_chunk)
  end
  ctx:after(1, next_chunk)
end

local function copy(ctx, source, name, target, target_name, size, active, done)
  if size == 0 then
    local ok, err = target:write(target_name, "")
    return done(ctx, ok, err)
  end
  local parts = size <= 262144 and {} or nil
  stream(ctx, source, name, size, active, function(bytes, offset)
    if parts then
      parts[#parts + 1] = bytes
      return true
    end
    if offset == 0 then return target:write(target_name, bytes) end
    return target:append(target_name, bytes)
  end, function(current, ok, err)
    if ok and parts then ok, err = target:write(target_name, table.concat(parts)) end
    return done(current, ok, err)
  end)
end

local function prefix_matches(ctx, fs, name, original, size, active, done)
  local staging = ctx.files
  stream(ctx, fs, name, size, active, function(bytes, offset)
    if staging:read(original, offset, #bytes) ~= bytes then return nil, "different_content" end
    return true
  end, done)
end

local function clean(ctx)
  ctx.files:remove(Destination.stage)
  ctx.files:remove(Destination.backup)
  ctx.files:remove(Destination.rename_backup)
end

local function clear_reader_cache(ctx)
  local raw, err = ctx.storage:read("reader-cache.json")
  if not raw then
    if err == "not_found" then return true end
    return nil, err or "io_error"
  end
  local cached = ctx.json:decode(raw)
  if type(cached) == "table" and type(cached.name) == "string" and
    cached.name:match("^__drive_read_%x+%.%w+$") then
    local removed, reason = ctx.files:remove(cached.name)
    if not removed and reason ~= "not_found" then return nil, reason or "io_error" end
  end
  return ctx.storage:remove("reader-cache.json")
end

return {
  checked_size = checked_size,
  copy = copy,
  prefix_matches = prefix_matches,
  clean = clean,
  clear_reader_cache = clear_reader_cache,
}
