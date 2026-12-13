local Drive = require("drive")
local Destination = require("destination")
local Catalog = require("catalog")
local Manifest = require("manifest_store")
local Files = require("sync_files")
local Recovery = require("sync_recovery")

-- Keep new features in separate require modules.
local Sync = {}
Sync.__index = Sync
Sync.recover = Recovery.recover
Sync.check = require("sync_check")
Sync.max_bytes = 8 * 1024 * 1024

Sync.max_files = 300
local READER_CACHE = "reader-cache.json"
local STAGE, BACKUP, SOURCE = Destination.stage, Destination.backup, Destination.rename_backup
local name_key = Destination.name_key

local function good_md5(hash)
  return type(hash) == "string" and #hash == 32 and hash:match("^%x+$") ~= nil
end

local function valid_record(entry)
  return type(entry) == "table" and Destination.valid_name(entry.name) and
    type(entry.size) == "number" and entry.size >= 0 and entry.size <= Sync.max_bytes and
    math.tointeger(entry.size) ~= nil and good_md5(entry.md5) and
    type(entry.id) == "string" and entry.id ~= "" and
    (entry.downloaded_at == nil or type(entry.downloaded_at) == "string") and
    (entry.downloaded_order == nil or (type(entry.downloaded_order) == "number" and
      math.tointeger(entry.downloaded_order) and entry.downloaded_order >= 1))
end

local function prefer_record(fs, entry, previous)
  if fs then
    local present = fs:size(entry.name) ~= nil
    local previous_present = fs:size(previous.name) ~= nil
    if present ~= previous_present then return present end
  end
  local time, previous_time = entry.downloaded_at or "", previous.downloaded_at or ""
  if time ~= previous_time then return time > previous_time end
  return entry.name < previous.name
end

function Sync.new()
  return setmetatable({ phase = "idle", paths = {}, local_files = {}, present = {}, counts = {},
    manifest = Manifest.new(), sequence = 0 }, Sync)
end

function Sync:load(ctx)
  local data, err = self.manifest:load(ctx)
  if not data then
    self.load_error = err or "invalid_manifest"
    return
  end
  if type(data) == "table" and data.version == 1 then
    data.paths = { [Destination.default] = { entries = data.entries } }
    if type(data.pending) == "table" then data.pending.path = Destination.default end
    data.version = 2
  end
  if type(data) ~= "table" or (data.version ~= 2 and data.version ~= 3 and data.version ~= 4) or type(data.paths) ~= "table" then
    self.load_error = "invalid_manifest"
    return
  end
  local legacy = data.version == 2
  for path, stored in pairs(data.paths) do
    if type(path) ~= "string" or type(stored) ~= "table" or type(stored.entries) ~= "table" then
      self.load_error = "invalid_manifest"
      return
    end
    local by_id, names = {}, {}
    local fs
    for key, entry in pairs(stored.entries) do
      if not valid_record(entry) then
        self.load_error = "invalid_manifest"
        return
      end
      self.sequence = math.max(self.sequence, entry.downloaded_order or 0)
      local folded = name_key(entry.name)
      local expected = legacy and entry.name:lower() or entry.id
      if key ~= expected or names[folded] then
        self.load_error = "invalid_manifest"
        return
      end
      names[folded] = true
      if legacy then
        local previous = by_id[entry.id]
        if previous and fs == nil then fs = Destination.open(ctx, path) or false end
        if not previous or prefer_record(fs, entry, previous) then
          by_id[entry.id] = entry
        end
      end
    end
    if legacy then stored.entries = by_id end
    stored.checked = nil
  end
  local pending = data.pending
  if pending and (type(pending) ~= "table" or type(pending.path) ~= "string" or
    not valid_record(pending.file) or (pending.old and (not valid_record(pending.old) or
    pending.old.id ~= pending.file.id or name_key(pending.old.name) ~= name_key(pending.file.name))) or
    (pending.rename_from and (pending.old or not valid_record(pending.rename_from) or
    pending.rename_from.id ~= pending.file.id or pending.rename_from.name == pending.file.name)) or
    (pending.target_backup_size ~= nil and (type(pending.target_backup_size) ~= "number" or
      not math.tointeger(pending.target_backup_size) or pending.target_backup_size < 0 or
      pending.target_backup_size > Sync.max_bytes)) or
    (pending.source_backed_up ~= nil and (pending.source_backed_up ~= true or not pending.rename_from))) then
    self.load_error = "invalid_manifest"
    return
  end
  self.paths, self.pending = data.paths, pending
  if type(data.sequence) == "number" and math.tointeger(data.sequence) then
    self.sequence = math.max(self.sequence, data.sequence)
  end
end

function Sync:records(path)
  local records = self.paths[path]
  if not records then
    records = { entries = {} }
    self.paths[path] = records
  end
  return records
end

local function list_files(ctx, path)
  local fs, err = Destination.open(ctx, path)
  if not fs then return nil, err end
  local items, list_err = fs:list()
  if not items then return nil, list_err end
  local found = {}
  for _, file in ipairs(items) do
    if not file.dir and Destination.valid_name(file.name) then found[name_key(file.name)] = file end
  end
  return found
end

function Sync:refresh(ctx, path)
  local found, err = list_files(ctx, path)
  if not found then return nil, err end
  self.local_files, self.path, self.present[path] = found, path, found
  return true
end

function Sync:owner(records, name)
  local key = name_key(name)
  for id, entry in pairs(records.entries) do
    if name_key(entry.name) == key then return id end
  end
end

function Sync:state(file)
  if file.folder or not file.md5 then return "unavailable" end
  local records = self:records(self.path or Destination.default)
  local saved = records.entries[file.id]
  if not saved then
    if file.unsafe_local_name or not Destination.accepts(self.path or Destination.default, file.name) then return "unavailable" end
    return self.local_files[name_key(file.name)] and self:owner(records, file.name) and "conflict" or "missing"
  end
  local local_file = self.local_files[name_key(saved.name)]
  if not local_file or self:installing(self.path, saved.name) then return "missing" end
  if name_key(saved.name) ~= name_key(file.name) then
    if file.unsafe_local_name or not Destination.accepts(self.path or Destination.default, file.name) then return "unavailable" end
    if self.local_files[name_key(file.name)] and self:owner(records, file.name) then return "conflict" end
    return "changed", saved.downloaded_at, saved.name
  end
  local current = saved.size == local_file.size and saved.size == file.size and saved.md5 == file.md5
  return current and "current" or "changed", saved.downloaded_at
end

local function oldest(a, b)
  local x, y = a.entry, b.entry
  local order, other_order = x.downloaded_order or 0, y.downloaded_order or 0
  if order ~= other_order then return order < other_order end
  local date, other_date = x.downloaded_at or "", y.downloaded_at or ""
  if date ~= other_date then return date < other_date end
  if a.path ~= b.path then return a.path < b.path end
  return x.id < y.id
end

function Sync:save(ctx, pending, completed, after_delete, done)
  local records, key, previous
  local sequence = self.sequence
  local retired = {}
  if completed then
    records, key = self:records(completed.path), completed.file.id
    previous = records.entries[key]
    local target = name_key(completed.file.name)
    for id, entry in pairs(records.entries) do
      if id ~= key and name_key(entry.name) == target then
        retired[#retired + 1] = { entry = entry, entries = records.entries, id = id }
        records.entries[id] = nil
        break
      end
    end
    if not previous then
      local missing, count = {}, 0
      for path, stored in pairs(self.paths) do
        local listed = self.present[path]
        for id, entry in pairs(stored.entries) do
          count = count + 1
          if listed and not listed[name_key(entry.name)] then
            missing[#missing + 1] = { path = path, entry = entry, entries = stored.entries, id = id }
          end
        end
      end
      if count >= self.max_files then
        local excess = count - self.max_files + 1
        if #missing < excess then
          for _, item in ipairs(retired) do item.entries[item.id] = item.entry end
          return done(ctx, nil, "local_capacity")
        end
        table.sort(missing, oldest)
        for i = 1, excess do
          local item = missing[i]
          item.entries[item.id] = nil
          retired[#retired + 1] = item
        end
      end
    end
    records.entries[key] = completed.file
    sequence = math.max(sequence, completed.file.downloaded_order or 0)
  end
  self.saving = true
  return self.manifest:save(ctx, self.paths, pending, sequence, after_delete or #retired > 0, function(current, ok, err)
    self.saving = false
    if ok then
      self.pending, self.sequence = pending, sequence
    elseif records then
      records.entries[key] = previous
      for _, item in ipairs(retired) do item.entries[item.id] = item.entry end
    end
    return done(current, ok, err)
  end)
end

local function reader_cache_key(ctx, path, id)
  return ctx.hex:encode(ctx.hash:sha256(path .. "\n" .. id))
end

local function clear_reader_copy(ctx, files)
  local raw
  for _, item in ipairs(files) do
    if item.path ~= Destination.default then raw = ctx.storage:read(READER_CACHE); break end
  end
  local cached = raw and ctx.json:decode(raw)
  if type(cached) ~= "table" or type(cached.name) ~= "string" or
    not cached.name:match("^__drive_read_%x+%.%w+$") then return end
  for _, item in ipairs(files) do
    if cached.path == item.path and cached.id == item.entry.id then
      if ctx.files:remove(cached.name) then ctx.storage:remove(READER_CACHE) end
      return
    end
  end
end

function Sync:reconcile(ctx, path, all_paths, done)
  if self.load_error then return done(ctx, nil, self.load_error) end
  self.reconciling = true
  local paths = { path }
  if all_paths then
    for saved_path in pairs(self.paths) do
      if saved_path ~= path then paths[#paths + 1] = saved_path end
    end
  end
  local i = 0
  local function scan(current)
    i = i + 1
    local scan_path = paths[i]
    local found, err = list_files(current, scan_path)
    self.present[scan_path] = found
    if scan_path == path then
      self.local_files, self.path = found or {}, path
      if not found then
        self.reconciling = false
        return done(current, nil, err)
      end
    end
    if i < #paths then return current:after(1, scan) end
    self.reconciling = false
    return done(current, true)
  end
  return scan(ctx)
end

function Sync:storage_ready(path)
  local index = self.manifest.index
  return not self.load_error and not self.pending and not (index and index.changed)
    and self.present[path] ~= nil
end

function Sync:initialize(ctx, path, done)
  if self.load_error then return done(ctx, nil, self.load_error) end
  return self.manifest:finish(ctx, function(current, ok, finish_err)
    if not ok then return done(current, nil, finish_err) end
    if self:storage_ready(path) then return done(current, true) end
    return self:prepare(current, path, self.pending ~= nil, done)
  end)
end

function Sync:prepare(ctx, path, all_paths, done)
  return self:reconcile(ctx, path, all_paths, function(current, ok, err)
    if not ok or not self.pending then return done(current, ok, err) end
    local pending_path = self.pending.path
    return self:recover(current, function(after, recovered, reason)
      if not recovered then return done(after, nil, reason) end
      if pending_path ~= path then self.present[pending_path] = list_files(after, pending_path) end
      local refreshed, refresh_err = self:refresh(after, path)
      return done(after, refreshed, refresh_err)
    end)
  end)
end

function Sync:installing(path, name)
  local pending = self.pending
  if not pending or pending.path ~= path then return false end
  local folded = name_key(name)
  return name_key(pending.file.name) == folded or
    (pending.rename_from and name_key(pending.rename_from.name) == folded) or false
end

function Sync:local_entry(file)
  local saved = self:records(self.path or Destination.default).entries[file.id]
  if saved and self.local_files[name_key(saved.name)] and not self:installing(self.path, saved.name) then
    return saved
  end
end

function Sync:file_count()
  local count = 0
  for path, records in pairs(self.paths) do
    local listed = self.present[path]
    for _, entry in pairs(records.entries) do
      if not listed or listed[name_key(entry.name)] then count = count + 1 end
    end
  end
  return count
end

function Sync:files_by_age()
  local files = {}
  for path, records in pairs(self.paths) do
    local listed = self.present[path]
    if listed then
      for _, entry in pairs(records.entries) do
        if listed[name_key(entry.name)] then files[#files + 1] = { path = path, entry = entry } end
      end
    end
  end
  table.sort(files, oldest)
  return files
end

function Sync:delete_records(ctx, files, done)
  local i, removed = 0, {}
  local function step(current)
    i = i + 1
    local item = files[i]
    local reason
    if item then
      local fs, err = Destination.open(current, item.path)
      local ok
      if fs then ok, err = fs:remove(item.entry.name) end
      if ok then
        local records = self:records(item.path)
        records.entries[item.entry.id] = nil
        removed[#removed + 1] = item
        local listed = self.present[item.path]
        if listed then listed[name_key(item.entry.name)] = nil end
        return current:after(1, step)
      end
      reason = err or "io_error"
    end
    if #removed == 0 then return done(current, not reason, reason, removed) end
    clear_reader_copy(current, removed)
    return self:save(current, self.pending, nil, true, function(after, ok, err)
      if after.log then after.log:info("drive-sync deleted local files: " .. #removed) end
      return done(after, ok and not reason, err or reason, removed)
    end)
  end
  return step(ctx)
end

function Sync:delete_local(ctx, file, done)
  if self.run or self.saving or self.reconciling or self.reading or self.pending or self.load_error then
    return done(ctx, nil, self.load_error or "recovery_needed")
  end
  local entry = self:local_entry(file)
  if not entry then return done(ctx, true) end
  return self:delete_records(ctx, { { path = self.path, entry = entry } }, done)
end

function Sync:stop(ctx, phase, err)
  local run = self.run
  self.phase, self.err, self.run, self.job = phase, err, nil, nil
  self.resume_sync, self.evicting = nil, nil
  if not self.pending then Files.clean(ctx) end
  if self.path then self:refresh(ctx, self.path) end
  if ctx.log then
    ctx.log:info(string.format("drive-sync phase=%s updated=%d renamed=%d unchanged=%d conflicts=%d unsupported=%d error=%s",
      phase, self.counts.updated or 0, self.counts.renamed or 0, self.counts.unchanged or 0,
      self.counts.conflicts or 0, self.counts.unsupported or 0, err or "-"))
  end
  if self.on_done then self.on_done(ctx, run and run.done or 0, run and #run.queue or nil) end
  ctx:invalidate()
end

function Sync:cancel(ctx)
  if self.starting then self.starting.cancelled = true; return end
  if not self.run then return end
  if self.run.cancelled then return end
  if self.pending or self.saving or self.evicting then
    self.run.cancelled = true
    self.phase = "cancelling"
    return ctx:invalidate()
  end
  if self.job then self.job:cancel() end
  return self:stop(ctx, "cancelled")
end

function Sync:after_reader(ctx, step)
  if self.reading then
    self.resume_sync = step
  else
    return step(ctx)
  end
end

function Sync:commit(ctx, run, file, local_name, source, reuse_local, target_size)
  local new = { id = file.id, name = local_name, size = file.size, md5 = file.md5,
    downloaded_at = Catalog.time_text(ctx), modifiedTime = file.modifiedTime,
    downloaded_order = self.sequence + 1 }
  if reuse_local then new.downloaded_at, new.downloaded_order = source.downloaded_at, source.downloaded_order end
  local pending = { path = self.path, file = new, rename_from = source,
    target_backup_size = target_size, source_backed_up = source and not reuse_local or nil }
  local function active() return self.run == run end
  self.phase = "saving"

  local function install(current)
    if self.reading then return self:after_reader(current, install) end
    return self:save(current, pending, nil, false, function(after, ok, err)
      if not ok then return self:stop(after, "error", err) end
      if self.on_files then self.on_files(after) end
      return Files.copy(after, after.files, STAGE, run.fs, local_name, file.size, active, function(ready, written, reason)
        if not written then return self:stop(ready, "error", reason) end
        if source then
          local size, size_err = Files.checked_size(run.fs, source.name)
          if size_err or size ~= source.size then return self:stop(ready, "error", size_err or "recovery_conflict") end
          local removed, remove_err = run.fs:remove(source.name)
          if not removed then return self:stop(ready, "error", remove_err) end
        end
        return self:save(ready, nil, { path = self.path, file = new }, false, function(final, saved, save_err)
          if not saved then return self:stop(final, "error", save_err) end
          Files.clean(final)
          if source then
            local old_key = name_key(source.name)
            run.owners[old_key], self.local_files[old_key] = nil, nil
            self.counts.renamed = self.counts.renamed + 1
          end
          local key = name_key(local_name)
          run.owners[key], self.local_files[key] = file.id, { name = local_name, size = file.size }
          if not reuse_local then self.counts.updated = self.counts.updated + 1 end
          if self.on_files then self.on_files(final) end
          return self:next_file(final, run)
        end)
      end)
    end)
  end

  local function save_source(current)
    if not pending.source_backed_up then return install(current) end
    return Files.copy(current, run.fs, source.name, current.files, SOURCE, source.size, active, function(after, ok, err)
      if not ok then return self:stop(after, "error", err) end
      return install(after)
    end)
  end

  if target_size == nil then return save_source(ctx) end
  return Files.copy(ctx, run.fs, local_name, ctx.files, BACKUP, target_size, active, function(current, ok, err)
    if not ok then return self:stop(current, "error", err) end
    return save_source(current)
  end)
end

function Sync:require_space(ctx, run, file, target, existing)
  local needed = self:file_count() - self.max_files + (file and 1 or 0)
  if needed <= 0 then
    if not file then return self:next_file(ctx, run) end
    return self:download(ctx, run, file, target, nil, existing)
  end
  local files, remove = self:files_by_age(), {}
  if #files < needed then return self:stop(ctx, "error", "local_capacity") end
  for i = 1, needed do remove[i] = files[i] end
  run.capacity = { file = file, name = target, existing = existing, remove = remove }
  self.phase = "capacity"
  if self.on_capacity then return self.on_capacity(ctx, run.capacity) end
  return self:stop(ctx, "error", "local_capacity")
end

function Sync:resolve_capacity(ctx, remove_oldest)
  local run = self.run
  if not run or not run.capacity then return end
  local choice = run.capacity
  run.capacity = nil
  if not remove_oldest then return self:stop(ctx, "cancelled") end
  if choice.file then
    return self:download(ctx, run, choice.file, choice.name, nil, choice.existing, choice.remove)
  end
  return self:evict(ctx, run, choice.remove, function(current)
    if run.cancelled then return self:stop(current, "cancelled") end
    return self:next_file(current, run)
  end)
end

function Sync:evict(ctx, run, files, done)
  if self.reading then
    return self:after_reader(ctx, function(current) return self:evict(current, run, files, done) end)
  end
  self.phase, self.evicting = "evicting", files
  ctx:invalidate()
  return self:delete_records(ctx, files, function(after, ok, err, deleted)
    if self.run ~= run then return end
    self.evicting = nil
    for _, item in ipairs(deleted) do
      if item.path == self.path then run.owners[name_key(item.entry.name)] = nil end
    end
    if self.on_files then self.on_files(after) end
    if not ok then return self:stop(after, "error", err) end
    return done(after)
  end)
end

function Sync:download(ctx, run, file, local_name, source, expected_target, evict)
  self.phase = "downloading"
  local job, err = Drive.download(ctx, run.config, file, STAGE, function(current, bytes, reason)
    if self.run ~= run then return end
    self.job = nil
    if bytes == nil then return self:stop(current, "error", reason) end
    local staged, stage_err = Files.checked_size(current.files, STAGE)
    if bytes ~= file.size or staged ~= file.size then
      return self:stop(current, "error", stage_err or "download_size")
    end
    local function install(after)
      if run.cancelled then return self:stop(after, "cancelled") end
      return self:install_stage(after, run, file, local_name, source, false, expected_target)
    end
    if evict then return self:evict(current, run, evict, install) end
    return install(current)
  end)
  self.job = job
  if not job then return self:stop(ctx, "error", err) end
end

function Sync:install_stage(ctx, run, file, local_name, source, reuse_local, expected_target)
  local target, err = Files.checked_size(run.fs, local_name)
  if err then return self:stop(ctx, "error", err) end
  if target ~= expected_target or (target and target > self.max_bytes) then
    self.counts.conflicts = self.counts.conflicts + 1
    return self:next_file(ctx, run)
  end
  return self:commit(ctx, run, file, local_name, source, reuse_local, target)
end

function Sync:next_file(ctx, run)
  if self.run ~= run then return end
  run.done = run.index
  if run.cancelled or run.done >= #run.queue then
    return self:stop(ctx, run.cancelled and "cancelled" or "complete")
  end
  self.phase = "checking"
  ctx:invalidate()
  local timer, timer_err = ctx:after(run.done > 0 and 500 or 1, function(current)
    if self.run ~= run then return end
    self.job = nil
    if self.reading then
      return self:after_reader(current, function(after) return self:next_file(after, run) end)
    end
    run.index = run.index + 1
    local file = run.queue[run.index]
    local saved = self:records(self.path).entries[file.id]
    local source_name = saved and saved.name or file.name
    local rename = name_key(source_name) ~= name_key(file.name)
    local target_name = rename and file.name or source_name
    local target_key = name_key(target_name)
    local owner = run.owners[target_key]
    local size, err = Files.checked_size(run.fs, source_name)
    if err then return self:stop(current, "error", err) end
    local target_size = size
    if rename then
      target_size, err = Files.checked_size(run.fs, target_name)
      if err then return self:stop(current, "error", err) end
    end
    if (owner and owner ~= file.id) or (size and size > self.max_bytes) then
      self.counts.conflicts = self.counts.conflicts + 1
      return self:next_file(current, run)
    end
    if not saved or size == nil then
      if size == nil then self.local_files[name_key(source_name)] = nil end
      return self:require_space(current, run, file, target_name, target_size)
    end

    local same_version = size == saved.size and size == file.size and file.md5 == saved.md5
    if not rename then
      if not same_version then return self:download(current, run, file, target_name, nil, target_size) end
      self.counts.unchanged = self.counts.unchanged + 1
      return self:next_file(current, run)
    end

    local source = { id = saved.id, name = source_name, size = size, md5 = saved.md5,
      downloaded_at = saved.downloaded_at, downloaded_order = saved.downloaded_order }
    if not same_version then return self:download(current, run, file, target_name, source, target_size) end
    return Files.copy(current, run.fs, source_name, current.files, STAGE, size, function()
      return self.run == run
    end, function(after, ok, reason)
      if not ok then return self:stop(after, "error", reason) end
      return self:install_stage(after, run, file, target_name, source, true, target_size)
    end)
  end)
  self.job = timer
  if not timer then return self:stop(ctx, "error", timer_err or "io_error") end
end

function Sync:start(ctx, path, config, files, mode, selected)
  if self.run or self.starting then return end
  self.counts = { updated = 0, renamed = 0, unchanged = 0, conflicts = 0, unsupported = 0 }
  if self.load_error then return self:stop(ctx, "error", self.load_error) end
  if not config then return self:stop(ctx, "error", "missing_directory") end
  self.phase = "recovering"
  local starting = {}
  self.starting = starting
  local function start_queue(current, ready, err)
    self.starting = nil
    if not ready then return self:stop(current, "error", err) end
    if starting.cancelled then return self:stop(current, "cancelled") end
    local fs, location_err = Destination.open(current, path)
    if not fs then return self:stop(current, "error", location_err) end
    local records = self:records(path)
    local owners = {}
    for id, entry in pairs(records.entries) do
      local key = name_key(entry.name)
      if self.local_files[key] then owners[key] = id end
    end
    local candidates, names, duplicates, queue = {}, {}, {}, {}
    local selection_found = not selected
    for _, file in ipairs(files) do
      if selected and selected.id == file.id then selection_found = true end
      if not file.folder and file.md5 and file.size <= self.max_bytes and
        not file.unsafe_local_name and Destination.accepts(path, file.name) then
        local saved = records.entries[file.id]
        local key = name_key(file.name)
        if not saved or name_key(saved.name) ~= key then
          if names[key] then duplicates[key] = true end
          names[key] = true
        end
        candidates[#candidates + 1] = file
      elseif not file.folder then
        self.counts.unsupported = self.counts.unsupported + 1
      end
    end
    if not selection_found then return self:stop(current, "error", "http_404") end
    for _, file in ipairs(candidates) do
      if not selected or selected.id == file.id then
        local saved, key = records.entries[file.id], name_key(file.name)
        if (not saved or name_key(saved.name) ~= key) and duplicates[key] then
          self.counts.conflicts = self.counts.conflicts + 1
        elseif self:state(file) == "current" then
          self.counts.unchanged = self.counts.unchanged + 1
        else
          queue[#queue + 1] = file
        end
      end
    end
    local run = { fs = fs, queue = queue, config = config, index = 0, done = 0, owners = owners,
      mode = mode }
    self.run, self.phase = run, "checking"
    if self.on_files then self.on_files(current) end
    current:invalidate()
    if mode == "bulk" then return self:require_space(current, run) end
    return self:next_file(current, run)
  end
  return self:prepare(ctx, path, true, function(current, ready, reason)
    if ready then Files.clean(current) end
    return start_queue(current, ready, reason)
  end)
end

local readable = { epub = true, txt = true, xtc = true, xtch = true, xtcz = true }

function Sync:open(ctx, file, done)
  if self.reading then return done(ctx, nil, "busy") end
  local saved = self:local_entry(file)
  if not saved then return done(ctx, nil, "file_changed") end
  for _, item in ipairs(self.evicting or {}) do
    if item.path == self.path and item.entry.id == saved.id then return done(ctx, nil, "busy") end
  end
  local local_name = saved.name
  local ext = local_name:match("%.([%w]+)$")
  ext = ext and ext:lower()
  if not readable[ext] then return done(ctx, nil, "unsupported_format") end
  local fs, err = Destination.open(ctx, self.path)
  if not fs then return done(ctx, nil, err) end
  local size, reason = Files.checked_size(fs, local_name)
  if size == nil or size > self.max_bytes then return done(ctx, nil, reason or "file_changed") end
  local opts = { name = local_name }
  if self.path == Destination.default then
    if not ctx.system:can_open("file", opts) then return done(ctx, nil, "unsupported_format") end
    return ctx.system:open("file", opts)
  end
  local alias = "__drive_read_" .. reader_cache_key(ctx, self.path, file.id) .. "." .. ext
  local raw = ctx.storage:read(READER_CACHE)
  local cached = raw and ctx.json:decode(raw)
  opts.name = alias
  if type(cached) == "table" and cached.name == alias and cached.md5 == saved.md5 and cached.size == size and
    ctx.files:size(alias) == size and ctx.system:can_open("file", opts) then
    return ctx.system:open("file", opts)
  end
  if type(cached) == "table" and type(cached.name) == "string" and cached.name ~= alias and
    cached.name:match("^__drive_read_%x+%.%w+$") then
    ctx.files:remove(cached.name)
  end
  self.reading = true
  Files.copy(ctx, fs, local_name, ctx.files, alias, size, function() return true end,
    function(current, ok, copy_err)
      self.reading = false
      local resume = self.resume_sync
      self.resume_sync = nil
      if ok and current.system:can_open("file", opts) then
        local encoded = current.json:encode({ name = alias, path = self.path, id = saved.id,
          md5 = saved.md5, size = size })
        if encoded then current.storage:write(READER_CACHE, encoded) end
        return current.system:open("file", opts)
      end
      if resume then current:after(1, resume) end
      return done(current, nil, copy_err or "unsupported_format")
    end)
end

return Sync
