local Destination = require("destination")

local function check(self, ctx, path, done, options)
  if self.load_error then return done(ctx, nil, self.load_error) end
  local ok, err = self:refresh(ctx, path)
  if not ok then return done(ctx, nil, err) end
  local records, report = self:records(path).entries, { present = 0, missing = 0 }
  local function count(entry)
    local key = entry and self.local_files[Destination.name_key(entry.name)] and "present" or "missing"
    report[key] = report[key] + 1
  end
  if not options then
    for _, entry in pairs(records) do count(entry) end
    return done(ctx, report)
  end

  local ids = {}
  for _, row in ipairs(options.rows) do
    if not row.folder and row.md5 and row.size <= self.max_bytes and not row.unsafe_local_name and
      Destination.accepts(path, row.name) then
      ids[#ids + 1] = row.id
    end
  end
  local scanned = 0
  local function batch(current)
    if not options.active() then return end
    local limit = math.min(scanned + 16, #ids)
    for i = scanned + 1, limit do count(records[ids[i]]) end
    scanned = limit
    options.progress(current, scanned, #ids)
    if scanned == #ids then return done(current, report) end
    return current:after(1, batch)
  end
  options.progress(ctx, 0, #ids)
  return ctx:after(1, batch)
end

return check
