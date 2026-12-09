local Destination = require("destination")
local Files = require("sync_files")

local Recovery = {}
local STAGE, BACKUP, SOURCE = Destination.stage, Destination.backup, Destination.rename_backup
local name_key = Destination.name_key

function Recovery:recover(ctx, done)
  local pending = self.pending
  if not pending then return done(ctx, true) end
  local fs, err = Destination.open(ctx, pending.path)
  if not fs then return done(ctx, nil, err) end

  local new, source = pending.file, pending.rename_from
  local backup_size = pending.target_backup_size or (pending.old and pending.old.size)
  local staged, stage_err = Files.checked_size(ctx.files, STAGE)
  local target, target_err = Files.checked_size(fs, new.name)
  if stage_err or target_err then return done(ctx, nil, stage_err or target_err) end
  local have_stage = staged == new.size
  local active = function() return self.pending == pending end
  local have_source, same_path = false, false

  if source then
    same_path = name_key(source.name) == name_key(new.name)
    local entries, list_err = fs:list()
    if not entries then return done(ctx, nil, list_err) end
    local have_target = false
    for _, entry in ipairs(entries) do
      if not entry.dir and entry.name == source.name then have_source = true end
      if name_key(entry.name) == name_key(new.name) then
        if entry.dir or (entry.name ~= source.name and entry.name ~= new.name) then
          return done(ctx, nil, "recovery_conflict")
        end
        if entry.name == new.name then have_target = true end
      end
    end
    if same_path and have_source then
      if have_target then return done(ctx, nil, "recovery_conflict") end
      target = nil
    end
  end

  local function finish(current, installed)
    local completed = installed and { path = pending.path, file = new } or nil
    return self:save(current, nil, completed, false, function(after, ok, reason)
      if ok then Files.clean(after) end
      return done(after, ok, reason)
    end)
  end

  local function remove_source()
    if not have_source then return true end
    local removed, reason = fs:remove(source.name)
    if removed then have_source = false end
    return removed, reason
  end

  local function install(current, already_written)
    local function write(ready)
      if same_path and have_source then
        local removed, reason = remove_source()
        if not removed then return done(ready, nil, reason) end
      end
      local function installed(after, ok, reason)
        if not ok then return done(after, nil, reason) end
        local removed, remove_err = remove_source()
        if not removed then return done(after, nil, remove_err) end
        return finish(after, true)
      end
      if already_written then return installed(ready, true) end
      return Files.copy(ready, ready.files, STAGE, fs, new.name, new.size, active, installed)
    end

    if not have_source then return write(current) end
    local size, reason = Files.checked_size(fs, source.name)
    if size ~= source.size then return done(current, nil, reason or "recovery_conflict") end
    local reference = pending.source_backed_up and SOURCE or STAGE
    local function source_mismatch(after)
      -- Legacy rename/update journals did not keep a copy of the original bytes.
      if not pending.source_backed_up and target == nil then return finish(after, false) end
      return done(after, nil, "recovery_conflict")
    end
    if Files.checked_size(current.files, reference) ~= size then
      return source_mismatch(current)
    end
    return Files.prefix_matches(current, fs, source.name, reference, size, active, function(after, matches)
      if not matches then return source_mismatch(after) end
      return write(after)
    end)
  end

  local function original(current)
    if backup_size == nil or Files.checked_size(current.files, BACKUP) ~= backup_size then
      if target == nil and have_stage then return install(current, false) end
      if target == nil and backup_size == nil and (not source or have_source) then return finish(current, false) end
      return done(current, nil, target and "recovery_conflict" or "recovery_needed")
    end
    if target == nil then
      if have_stage then return install(current, false) end
      return Files.copy(current, current.files, BACKUP, fs, new.name, backup_size, active, function(after, ok, reason)
        if not ok then return done(after, nil, reason) end
        return finish(after, false)
      end)
    end
    if target > backup_size then return done(current, nil, "recovery_conflict") end
    return Files.prefix_matches(current, fs, new.name, BACKUP, target, active, function(after, matches)
      if not matches then return done(after, nil, "recovery_conflict") end
      if have_stage then return install(after, false) end
      if target == backup_size then return finish(after, false) end
      return Files.copy(after, after.files, BACKUP, fs, new.name, backup_size, active, function(final, ok, reason)
        if not ok then return done(final, nil, reason) end
        return finish(final, false)
      end)
    end)
  end

  if target == nil or not have_stage or target > new.size then return original(ctx) end
  return Files.prefix_matches(ctx, fs, new.name, STAGE, target, active, function(current, matches)
    if not matches then return original(current) end
    return install(current, target == new.size)
  end)
end

return Recovery
