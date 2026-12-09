local Manifest = {}
Manifest.__index = Manifest

local index_name = "sync-manifest-index.json"
local limit = 32768
local head, tail = '{"version":4,"rows":[', ']}'

local function filename(i, staged)
  local base = staged and "sync-manifest-tmp" or "sync-manifest"
  return base .. (i == 1 and "" or "-" .. (i - 1)) .. ".json"
end

local function key(path, id)
  return path .. "\0" .. id
end

local function page()
  return { rows = {}, size = #head + #tail }
end

local function add(p, row)
  p.size = p.size + #row.raw + (#p.rows > 0 and 1 or 0)
  p.rows[#p.rows + 1] = row
end

local function encode(p)
  local parts = {}
  for i, row in ipairs(p.rows) do parts[i] = row.raw end
  return head .. table.concat(parts, ",") .. tail
end

local function each(ctx, items, apply, done)
  local i = 0
  local function step(current)
    i = i + 1
    if i > #items then return done(current, true) end
    local ok, err = apply(current, items[i])
    if not ok then return done(current, nil, err or "io_error") end
    current:after(1, step)
  end
  return step(ctx)
end

function Manifest.new()
  return setmetatable({ pages = {} }, Manifest)
end

function Manifest:load(ctx)
  local raw, err = ctx.storage:read(index_name)
  if not raw then
    if err ~= "not_found" then return nil, err end
    raw, err = ctx.storage:read(filename(1))
    if not raw then
      if err == "not_found" then return { version = 3, paths = {} } end
      return nil, err
    end
    self.exists = true
    return ctx.json:decode(raw)
  end

  local index = ctx.json:decode(raw)
  if type(index) ~= "table" or index.version ~= 4 or type(index.count) ~= "number" or
    not math.tointeger(index.count) or index.count < 0 or index.count > 255 or
    (index.changed and (type(index.changed) ~= "table" or type(index.old_count) ~= "number" or
      not math.tointeger(index.old_count) or index.old_count < 0 or index.old_count > 255)) then
    return nil, "invalid_manifest"
  end
  local staged, paths = {}, {}
  for _, i in ipairs(index.changed or {}) do
    if type(i) ~= "number" or not math.tointeger(i) or i < 1 or i > index.count or staged[i] then
      return nil, "invalid_manifest"
    end
    staged[i] = true
  end
  for i = 1, index.count do
    local contents, reason = ctx.storage:read(filename(i, staged[i]))
    if not contents then return nil, reason == "not_found" and "invalid_manifest" or reason end
    local data = ctx.json:decode(contents)
    if type(data) ~= "table" or data.version ~= 4 or type(data.rows) ~= "table" then
      return nil, "invalid_manifest"
    end
    local p = page()
    for _, row in ipairs(data.rows) do
      if type(row) ~= "table" or type(row.path) ~= "string" or type(row.entry) ~= "table" or
        type(row.entry.id) ~= "string" then return nil, "invalid_manifest" end
      local records = paths[row.path] or { entries = {} }
      paths[row.path] = records
      if records.entries[row.entry.id] then return nil, "invalid_manifest" end
      local encoded, encode_err = ctx.json:encode(row)
      if not encoded then return nil, encode_err end
      records.entries[row.entry.id] = row.entry
      add(p, { key = key(row.path, row.entry.id), entry = row.entry, checked = row.checked, raw = encoded })
    end
    self.pages[i] = p
  end
  self.index = index
  self.exists = true
  return { version = 4, paths = paths, pending = index.pending, sequence = index.sequence }
end

function Manifest:plan(ctx, paths, after_delete)
  local remaining, keys = {}, {}
  for path, records in pairs(paths) do
    for id, entry in pairs(records.entries) do
      local k = key(path, id)
      remaining[k] = { path = path, entry = entry }
      keys[#keys + 1] = k
    end
  end

  local pages, overflow = {}, {}
  local function row_for(k, old)
    local row = remaining[k]
    if not row then return end
    remaining[k] = nil
    if old and old.entry == row.entry and old.checked == nil then return old end
    local raw, err = ctx.json:encode(row)
    if not raw then return nil, err end
    return { key = k, entry = row.entry, raw = raw }
  end
  for _, old in ipairs(self.pages) do
    local p = page()
    for _, old_row in ipairs(old.rows) do
      local row, err = row_for(old_row.key, old_row)
      if err then return nil, err end
      if row then
        if p.size + #row.raw + 1 <= limit then add(p, row)
        else overflow[#overflow + 1] = row end
      end
    end
    if #p.rows > 0 then pages[#pages + 1] = p end
  end
  table.sort(keys)
  for _, k in ipairs(keys) do
    local row, err = row_for(k)
    if err then return nil, err end
    if row then overflow[#overflow + 1] = row end
  end
  local function append(rows)
    for _, row in ipairs(rows) do
      if #row.raw + #head + #tail > limit then return nil, "limit_exceeded" end
      local p = pages[#pages]
      if not p or p.size + #row.raw + 1 > limit then
        p = page()
        pages[#pages + 1] = p
      end
      add(p, row)
    end
    return true
  end
  local ok, err = append(overflow)
  if not ok then return nil, err end
  if after_delete then
    local largest, total = 0, 0
    for _, p in ipairs(pages) do
      largest, total = math.max(largest, p.size), total + p.size
    end
    if (#pages * largest - total) * 5 > largest * 6 then
      local all = {}
      for _, p in ipairs(pages) do
        for _, row in ipairs(p.rows) do all[#all + 1] = row end
      end
      pages = {}
      append(all)
    end
  end
  return pages
end

local function same_page(a, b)
  if not a or #a.rows ~= #b.rows then return false end
  for i, row in ipairs(a.rows) do
    if row.raw ~= b.rows[i].raw then return false end
  end
  return true
end

local function write_index(ctx, data)
  local raw, err = ctx.json:encode(data)
  if not raw then return nil, err end
  return ctx.storage:write(index_name, raw)
end

function Manifest:finish(ctx, done)
  local index = self.index
  if not index or not index.changed then return done(ctx, true) end
  local tasks = {}
  for _, i in ipairs(index.changed) do tasks[#tasks + 1] = { i = i, write = true } end
  for i = index.count + 1, index.old_count do tasks[#tasks + 1] = { i = i } end
  return each(ctx, tasks, function(current, task)
    if task.write then return current.storage:write(filename(task.i), encode(self.pages[task.i])) end
    return current.storage:remove(filename(task.i))
  end, function(current, ok, err)
    if not ok then return done(current, nil, err) end
    local clean = { version = 4, count = index.count, pending = index.pending, sequence = index.sequence }
    local stored, reason = write_index(current, clean)
    if not stored then return done(current, nil, reason) end
    self.index = clean
    return each(current, index.changed, function(c, i)
      c.storage:remove(filename(i, true))
      return true
    end, done)
  end)
end

function Manifest:save(ctx, paths, pending, sequence, after_delete, done)
  return self:finish(ctx, function(current, ready, reason)
    if not ready then return done(current, nil, reason) end
    local pages, err = self:plan(current, paths, after_delete)
    if not pages then return done(current, nil, err) end
    local changed = {}
    for i, p in ipairs(pages) do
      if not same_page(self.pages[i], p) then changed[#changed + 1] = i end
    end
    local old_count = self.index and self.index.count or 1
    local index = { version = 4, count = #pages, pending = pending, sequence = sequence }
    if #changed > 0 or old_count > #pages then
      index.changed, index.old_count = changed, old_count
    elseif self.index and self.index.pending == pending and self.index.sequence == sequence then
      return done(current, true)
    end
    -- Publish the index after all replacement chunks are durable. A restart
    -- reads those chunks directly until their normal filenames are restored.
    return each(current, changed, function(c, i)
      return c.storage:write(filename(i, true), encode(pages[i]))
    end, function(c, staged, stage_err)
      if not staged then return done(c, nil, stage_err) end
      local committed, commit_err = write_index(c, index)
      if not committed then return done(c, nil, commit_err) end
      self.pages, self.index = pages, index
      return self:finish(c, function(after, finished, finish_err)
        if not finished and after.log then
          after.log:info("drive-sync manifest cleanup deferred: " .. tostring(finish_err))
        end
        return done(after, true)
      end)
    end)
  end)
end

return Manifest
