local Drive = require("drive")
local Catalog = {}
Catalog.__index = Catalog

local CACHE = "drive-catalog.json"
local PAGE_LIMIT = 32

function Catalog.source_for(config)
  local identity = config.auth.record and config.auth.record.cache_id or ""
  return identity .. "\n" .. config.directory
end

function Catalog.new(config)
  return setmetatable({ config = config, rows = {}, loaded = false,
    source = Catalog.source_for(config) }, Catalog)
end

function Catalog:load(ctx)
  local raw = ctx.storage:read(CACHE)
  local cache = raw and ctx.json:decode(raw)
  if type(cache) ~= "table" or cache.version ~= 2 or
    type(cache.rows) ~= "table" or #cache.rows > Drive.max_items or type(cache.chain) ~= "table" or
    #cache.chain == 0 or #cache.chain > 9 then return end
  local same_account = cache.source == self.source
  if not same_account and (self.config.auth.record or type(cache.source) ~= "string" or
    cache.source:match("^[^\n]*\n(.*)$") ~= self.config.directory) then return end
  for _, row in ipairs(cache.rows) do
    if type(row) ~= "table" or type(row.id) ~= "string" or not row.id:match("^[%w_%-]+$") or
      type(row.name) ~= "string" or not utf8.len(row.name) or
      (row.md5 ~= nil and (type(row.md5) ~= "string" or not row.md5:match("^%x+$") or
        #row.md5 ~= 32 or type(row.size) ~= "number" or not math.tointeger(row.size) or row.size < 0)) then
      return
    end
  end
  for _, dir in ipairs(cache.chain) do
    if type(dir) ~= "table" or type(dir.id) ~= "string" or
      not dir.id:match("^[%w_%-]+$") then return end
  end
  self.rows, self.next_page, self.loaded = cache.rows, cache.next_page, true
  if type(cache.checked_at) == "string" and cache.checked_at:match("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d$") then
    self.checked_at = cache.checked_at
  end
  if same_account then
    self.chain = cache.chain
    self.parent = Drive.child(self.config, cache.chain[#cache.chain])
  end
end

function Catalog:clear(ctx)
  if self.run then return nil, "busy" end
  if ctx.storage:exists(CACHE) then
    local removed, err = ctx.storage:remove(CACHE)
    if not removed then return nil, err or "io_error" end
  end
  self.rows, self.loaded = {}, false
  self.next_page, self.chain, self.parent, self.checked_at = nil, nil, nil, nil
  return true
end

function Catalog:cancel()
  local run = self.run
  self.run = nil
  if run and run.job then run.job:cancel() end
end

function Catalog.time_text(ctx)
  local t = ctx.clock:now()
  if not t.valid then return nil end
  return string.format("%04d-%02d-%02d %02d:%02d", t.year, t.month, t.day, t.hour, t.minute)
end

function Catalog:fetch(ctx, mode, done)
  if self.run then return done(ctx, nil, "busy") end
  if not Drive.configured(self.config) then return done(ctx, nil, "missing_config") end
  if mode == "more" and not self.next_page then return done(ctx, true) end
  local run = { job = nil, seen = {}, pages = {}, requests = 0, rows = {} }
  local segments = Drive.path(self.config.directory)
  self.run = run
  if mode == "more" then
    for i, row in ipairs(self.rows) do
      run.rows[i], run.seen[row.id] = row, true
    end
  end

  local function finish(current, err)
    if self.run ~= run then return end
    self.run = nil
    return done(current, not err, err)
  end

  local function later(current, action)
    local timer, err = current:after(1, function(c)
      if self.run ~= run then return end
      run.job = nil
      return action(c)
    end)
    run.job = timer
    if not timer then return finish(current, err or "io_error") end
  end

  local function list(current, parent, page, callback, name)
    if self.run ~= run then return end
    local job, err = Drive.list(current, parent, page, function(c, items, reason, next_page)
      if self.run ~= run then return end
      run.job = nil
      if not items then return finish(c, reason or "invalid_response") end
      if next_page and (type(next_page) ~= "string" or #next_page > 512 or next_page == page) then
        return finish(c, "invalid_response")
      end
      return callback(c, items, next_page)
    end, name)
    run.job = job
    if not job then return finish(current, err or "io_error") end
  end

  local function collect(current, chain, page)
    if page then
      if run.pages[page] or run.requests >= PAGE_LIMIT then return finish(current, "too_many_files") end
      run.pages[page] = true
    end
    run.requests = run.requests + 1
    local parent = Drive.child(self.config, chain[#chain])
    list(current, parent, page, function(c, items, next_page)
      for _, item in ipairs(items) do
        local row = Drive.item(item)
        if row and not run.seen[row.id] then
          if #run.rows >= Drive.max_items then return finish(c, "too_many_files") end
          run.seen[row.id] = true
          run.rows[#run.rows + 1] = row
        end
      end
      if next_page and mode == "full" then
        return later(c, function(after) collect(after, chain, next_page) end)
      end
      local checked_at = mode == "more" and self.checked_at or Catalog.time_text(c)
      local raw, err = c.json:encode({ version = 2, source = self.source,
        rows = run.rows, chain = chain, next_page = next_page, checked_at = checked_at })
      if not raw then return finish(c, err or "io_error") end
      local saved, save_err = c.storage:write(CACHE, raw)
      if not saved then return finish(c, save_err or "io_error") end
      self.rows, self.parent, self.next_page = run.rows, parent, next_page
      self.loaded, self.checked_at, self.chain = true, checked_at, chain
      return finish(c)
    end)
  end

  if mode == "more" then return collect(ctx, self.chain, self.next_page) end

  local function resolve(current, chain)
    local name = segments[#chain]
    if not name then return collect(current, chain) end
    local parent = Drive.child(self.config, chain[#chain])
    local match, seen = nil, {}
    local function find(c, page)
      if page then
        if seen[page] or run.requests >= PAGE_LIMIT then return finish(c, "too_many_files") end
        seen[page] = true
      end
      run.requests = run.requests + 1
      list(c, parent, page, function(after, items, next_page)
        for _, item in ipairs(items) do
          local row = Drive.item(item)
          if row and row.folder and row.name == name then
            if match and match.id ~= row.id then return finish(after, "ambiguous_directory") end
            match = row
          end
        end
        if next_page then return later(after, function(next_ctx) find(next_ctx, next_page) end) end
        if not match then return finish(after, "missing_directory") end
        chain[#chain + 1] = { id = match.id, name = match.name, resourceKey = match.resourceKey }
        return later(after, function(next_ctx) resolve(next_ctx, chain) end)
      end, name)
    end
    return find(current)
  end

  local function folder_info(current, cfg, callback)
    local job, err = Drive.info(current, cfg, function(c, info, reason)
      if self.run ~= run then return end
      run.job = nil
      return callback(c, info, reason)
    end)
    run.job = job
    if not job then return finish(current, err or "io_error") end
  end

  local function verify(current, root, i)
    local item = self.chain[i]
    if not item then
      if mode == "verify" then return finish(current) end
      return collect(current, self.chain)
    end
    folder_info(current, Drive.child(self.config, item), function(c, info, reason)
      if not info and reason ~= "http_404" and reason ~= "not_folder" and reason ~= "http_403" then
        return finish(c, reason or "invalid_response")
      end
      local same_parent = false
      if info and type(info.parents) == "table" then
        for _, id in ipairs(info.parents) do
          if id == self.chain[i - 1].id then same_parent = true end
        end
      end
      if not same_parent or info.name ~= segments[i - 1] then
        self.parent, self.next_page = nil, nil
        return later(c, function(after) resolve(after, { root }) end)
      end
      return later(c, function(after) verify(after, root, i + 1) end)
    end)
  end

  folder_info(ctx, self.config, function(current, info, err)
    if not info then return finish(current, err or "invalid_response") end
    local root = { id = info.id, name = info.name, resourceKey = info.resourceKey }
    return later(current, function(c)
      if self.chain and #self.chain == #segments + 1 and self.chain[1].id == root.id then
        self.chain[1] = root
        return verify(c, root, 2)
      end
      if self.chain then self.parent, self.next_page = nil, nil end
      return resolve(c, { root })
    end)
  end)
end

return Catalog
