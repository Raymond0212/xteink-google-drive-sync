local OAuth = require("oauth")
local Drive = require("drive")
local Catalog = require("catalog")
local Destination = require("destination")
local Sync = require("sync")
local Controls = require("lib.view_controls")
local AuthView = require("lib.auth_view")
local FilesView = require("lib.files_view")
local SettingsView = require("lib.settings_view")
local LocalFiles = require("sync_files")
local tr = require("lib.tr")
local t, tn = tr.t, tr.tn

local function injected(value)
  if value:match("^__APP_CONFIG_") then return "" end
  return value
end

local auth = OAuth.new(injected("__APP_CONFIG_CLIENT_ID__"), injected("__APP_CONFIG_CLIENT_SECRET__"),
  injected("__APP_CONFIG_AUTHORIZATION_CODE__"))
local config = { auth = auth, folder = "root", directory = injected("__APP_CONFIG_DRIVE_PATH__") }
local valid_drive_path = Drive.path(config.directory) ~= nil

local S = { xs = 4, sm = 8, md = 16, lg = 24, margin = 16, hit = 44, radius = 8,
  radius_lg = 16, line = 2, dialog_w = 400 }
local ui, fonts, controls, auth_view, files_view, logo, qr, qr_has_credentials
local catalog, sync, location
local screen, files_page = "files", 1
local files_filter, actions_return_page = 1, nil
local row_source, row_filters, files_rows
local picker, dialog, work
local auth_return, auth_action, connecting, startup_pending, starting_storage, needs_auth
local reported_storage_warning
local tabs = { "files", "settings" }
local tab_index = { files = 1, settings = 2 }
local tab_labels

local error_keys = {
  reauthorize = true,
  oauth_client = true,
  oauth_secret = true,
  oauth_code_invalid = true,
  oauth_code_required = true,
  oauth_redirect = true,
  oauth_pkce = true,
  oauth_no_refresh = true,
  invalid_oauth_response = true,
  oauth_storage = true,
  oauth_save_unavailable = true,
  oauth_legacy = true,
  missing_config = true,
  invalid_drive_path = true,
  missing_directory = true,
  ambiguous_directory = true,
  not_folder = true,
  download_size = true,
  busy = true,
  no_network = true,
  timeout = true,
  io_error = true,
  limit_exceeded = true,
  invalid_manifest = true,
  invalid_response = true,
  recovery_conflict = true,
  recovery_needed = true,
  file_changed = true,
  unsupported_format = true,
  invalid_location = true,
  unsupported_location = true,
  http_403 = true,
  http_404 = true,
  http_429 = true,
}

local function error_text(err)
  if err == "local_capacity" then return t("error.local_capacity", { limit = Sync.max_files }) end
  if err == "too_many_files" then return t("error.too_many_files", { limit = Drive.max_items }) end
  if error_keys[err] then return t("error." .. err) end
  local status = type(err) == "string" and
    (err:match("^oauth_http_([1-5]%d%d)$") or err:match("^http_([1-5]%d%d)$"))
  return status and t("error.http_status", { status = status }) or t("error.generic")
end

local function go(ctx, page, focus, part)
  screen = page
  if focus then ui:focus(focus, part) end
  ctx:invalidate()
end

local function open_tab(ctx, page)
  if actions_return_page then
    files_page, actions_return_page = actions_return_page, nil
  end
  return go(ctx, page, "tabs", tab_index[page])
end

local function popup(ctx, choice)
  dialog = choice
  ui:focus(choice.action and "confirm_yes" or "confirm_cancel")
  ctx:invalidate()
end

local function notify(ctx, title, message, focus)
  return popup(ctx, { mode = "notice", title = title, text = message, focus = focus })
end

local function busy()
  return work or starting_storage or sync.reconciling or sync.reading
end

local function progress()
  if not work or work.mode == "delete" then return end
  local run = not work.reading_catalog and sync.run
  return run and run.done or work.done or 0, run and #run.queue or work.total
end

local function authorization_error(err)
  return err == "reauthorize" or err == "oauth_code_required" or err == "oauth_code_invalid" or
    err == "oauth_no_refresh" or err == "oauth_client" or err == "oauth_secret" or
    err == "oauth_pkce" or err == "oauth_redirect"
end

local function begin_auth(ctx, origin, action, err)
  auth_return, auth_action = origin, action
  if not qr then
    local url
    url, qr_has_credentials = auth:url(ctx)
    qr = ctx.qr:encode(url, { size = 352 })
  end
  local condition = auth:connection_error()
  if not err and condition == "oauth_code_required" then err = condition end
  local can_retry = not condition
  local notice = err and (not qr or err ~= "oauth_code_required") and error_text(err)
  auth_view.show_qr(qr, qr_has_credentials, notice, can_retry)
  return go(ctx, "auth_qr", can_retry and "retry_connection" or "auth_back")
end

local settings_errors = {
  invalid_drive_path = true, missing_config = true, missing_directory = true,
  ambiguous_directory = true, not_folder = true, invalid_location = true, unsupported_location = true,
  local_capacity = true,
}

local retry_errors = {
  no_network = true, timeout = true, io_error = true, busy = true,
  http_429 = true, http_500 = true, http_502 = true, http_503 = true, http_504 = true,
  download_size = true, file_changed = true, recovery_needed = true,
}

local function failure(ctx, err, details, focus, retry, auth_intent)
  local text = error_text(err)
  if details and details ~= "" then text = text .. "\n" .. details end
  local action, yes
  if authorization_error(err) then
    local origin = screen
    needs_auth = true
    yes = t("settings.reauth")
    action = function(current) return begin_auth(current, origin, auth_intent or "sync", err) end
  elseif settings_errors[err] then
    yes = t("common.go_settings")
    action = function(current) return open_tab(current, "settings") end
  elseif retry and retry_errors[err] then
    yes, action = t("common.retry"), retry
  end
  return popup(ctx, { mode = "notice", title = t("result.failed"), text = text,
    focus = focus, yes = yes, no = t("common.close"), action = action })
end

local function filtered_rows(filter)
  if row_source ~= catalog.rows then row_source, row_filters = catalog.rows, {} end
  if filter == 1 then return row_source end
  if not row_filters[filter] then
    local rows = {}
    for _, file in ipairs(row_source) do
      if not file.folder and (sync:local_entry(file) ~= nil) == (filter == 3) then
        rows[#rows + 1] = file
      end
    end
    row_filters[filter] = rows
  end
  return row_filters[filter]
end

local function with_session(ctx, run, done)
  if auth:has_new_code() then
    local job, err = auth:reconnect(ctx, function(current, ok, reason)
      run.auth_job = nil
      return done(current, ok, reason)
    end)
    if not job then return done(ctx, nil, err or "io_error") end
    run.auth_job = job
  elseif not auth.record or auth.revoked then
    return done(ctx, nil, auth:connection_error() or "reauthorize")
  else
    return done(ctx, true)
  end
end

local function bind_catalog(ctx)
  local source = Catalog.source_for(config)
  if not catalog or catalog.source ~= source then
    catalog = Catalog.new(config)
    catalog:load(ctx)
    files_page = 1
  end
  return catalog
end

local function counts_text(counts)
  if not counts then return "" end
  local lines = {}
  for _, key in ipairs({ "updated", "unchanged", "renamed", "conflicts", "unsupported" }) do
    if (counts[key] or 0) > 0 then lines[#lines + 1] = tn("result." .. key, counts[key]) end
  end
  return table.concat(lines, "\n")
end

local function finish_work(ctx, title, err, message)
  local finished = work
  local mode = finished and finished.mode
  work = nil
  row_source = nil
  local detail = message or ""
  if (mode == "catalog" or mode == "bulk" or mode == "single") and
    auth.storage_warning and auth.storage_warning ~= reported_storage_warning then
    reported_storage_warning = auth.storage_warning
    local warning = error_text(auth.storage_warning)
    detail = detail == "" and warning or detail .. "\n" .. warning
  end
  local focus = (needs_auth or authorization_error(err)) and "reauth" or
    (mode == "bulk" and screen == "settings" and "bulk" or "sync_catalog")
  if err then return failure(ctx, err, detail, focus, finished and finished.retry) end
  return notify(ctx, title, detail, focus)
end

local function start_work(ctx, mode, file)
  if busy() then return end
  if not valid_drive_path then return failure(ctx, "invalid_drive_path", nil, "sync_catalog") end
  local run = { mode = mode, reading_catalog = true, total = file and 1 or nil }
  run.retry = function(current) return start_work(current, mode, file) end
  work = run
  ui:focus("halt")
  ctx:invalidate()

  local function transfer(current, ok, err)
    if work ~= run then return end
    if not ok then return finish_work(current, t("result.failed"), err or "io_error") end
    if mode == "catalog" then
      return sync:check(current, location, function(after, report, reason)
        if work ~= run then return end
        if not report then return finish_work(after, t("result.failed"), reason) end
        local message = tn("result.present", report.present) .. "\n" .. tn("result.missing", report.missing)
        return finish_work(after, t("result.catalog_loaded"), nil, message)
      end, {
        rows = run.catalog.rows,
        active = function() return work == run end,
        progress = function(after, done, total)
          run.done, run.total = done, total
          after:invalidate()
        end,
      })
    end
    run.reading_catalog = false
    sync:start(current, location, run.catalog.parent, run.catalog.rows, mode, file)
  end

  local function fetch(current)
    if needs_auth and not auth:has_new_code() then return transfer(current, nil, "reauthorize") end
    return with_session(current, run, function(after, ok, err)
      if work ~= run then return end
      if not ok then return transfer(after, nil, err) end
      run.catalog = bind_catalog(after)
      return run.catalog:fetch(after, "full", transfer)
    end)
  end

  if mode == "catalog" then
    return sync:reconcile(ctx, location, false, function(current, ok, err)
      if not ok then return transfer(current, nil, err) end
      return fetch(current)
    end)
  end
  return fetch(ctx)
end

local function connect(ctx)
  if connecting then return end
  local run = {}
  connecting = run
  auth_view.show_connecting()
  go(ctx, "auth_connecting", "auth_back")
  local function connected(current, ok, err)
    if connecting ~= run then return end
    connecting = nil
    if not ok then return begin_auth(current, auth_return, auth_action, err or "io_error") end
    needs_auth = false
    local reload = auth_action == "load" or catalog.source ~= Catalog.source_for(config)
    open_tab(current, auth_return)
    if reload then return start_work(current, "catalog") end
    if auth.storage_warning then
      reported_storage_warning = auth.storage_warning
      return notify(current, t("result.connected"), error_text(auth.storage_warning))
    end
    return notify(current, t("result.connected"))
  end
  local job, err = auth:reconnect(ctx, connected)
  run.auth_job = job
  if not job then return connected(ctx, nil, err) end
end

local function cancel_work(ctx)
  if not work or work.mode == "delete" then return end
  if work.reading_catalog then
    if work.auth_job then work.auth_job:cancel() end
    if work.catalog then work.catalog:cancel() end
    local done, total = progress()
    return finish_work(ctx, t("result.cancelled"), nil,
      total and t("result.progress", { done = done, total = total }))
  end
  sync:cancel(ctx)
end

local function open_local(ctx, file)
  return sync:open(ctx, file, function(current, _, err)
    if err then return failure(current, err, nil, "files") end
  end)
end

local function select_file(ctx, file)
  if not file then return end
  if file.folder then return notify(ctx, t("common.folder"), t("files.folder_notice"), "files") end
  local status, _, old_name = sync:state(file)
  if status == "current" then return open_local(ctx, file) end
  if busy() then return end
  if status == "conflict" then return notify(ctx, t("result.failed"), t("files.name_conflict"), "files") end
  if file.size and file.size > Sync.max_bytes then
    return notify(ctx, t("result.failed"), t("files.too_large"), "files")
  end
  if status == "unavailable" then
    return notify(ctx, t("result.failed"), t("files.unavailable_notice"), "files")
  end
  if old_name then
    return popup(ctx, { mode = "single", file = file, title = t("confirm.rename_title"),
      text = t("confirm.rename_body", { old_name = old_name, new_name = file.name }), yes = t("confirm.update_file") })
  end
  local changed = status == "changed"
  return popup(ctx, { mode = "single", file = file,
    text = changed and t("confirm.replace_body", { name = file.name }) or file.name,
    title = t(changed and "confirm.replace_title" or "confirm.download_title"),
    yes = t(changed and "confirm.update_file" or "confirm.download_file") })
end

local function open_picker(ctx, path)
  if busy() then return end
  local entries, err = Destination.browse(ctx, path)
  if not entries then
    return failure(ctx, err or "io_error", nil, "location", function(current) return open_picker(current, path) end)
  end
  picker = { path = path, items = entries, page = 1 }
  return go(ctx, "picker", "sd_entries")
end

local function pick_parent(ctx)
  if picker.path == "/" then return go(ctx, "settings", "location") end
  local parent = picker.path:match("^(.*)/[^/]+$")
  return open_picker(ctx, parent == "" and "/" or parent)
end

local function use_destination(ctx, use_default)
  if busy() then return end
  if sync.pending then
    open_tab(ctx, "settings")
    return failure(ctx, "recovery_needed", nil, "location")
  end
  local changed, err
  if use_default then
    local saved
    saved, err = Destination.save(ctx, Destination.default)
    if saved then changed = Destination.default end
  else
    changed, err = Destination.choose(ctx, picker.path)
  end
  open_tab(ctx, "settings")
  if not changed then return failure(ctx, err or "io_error", nil, "location") end
  location = changed
  return sync:reconcile(ctx, location, false, function(current, ok, reason)
    row_source = nil
    if not ok then return failure(current, reason or "io_error", nil, "location") end
    return notify(current, t("settings.location_saved"), nil, "location")
  end)
end

local function disconnect(ctx)
  if busy() then return end
  local ok, err = auth:disconnect(ctx)
  if not ok then return failure(ctx, err or "io_error", nil, "disconnect", disconnect) end
  needs_auth, reported_storage_warning = true, nil
  bind_catalog(ctx)
  return notify(ctx, t("result.disconnected"), nil, "reauth")
end

local function clear_cache(ctx)
  if busy() then return end
  local ok, err = LocalFiles.clear_reader_cache(ctx)
  if ok then ok, err = catalog:clear(ctx) end
  if not ok then return failure(ctx, err or "io_error", nil, "clear_cache", clear_cache) end
  files_page = 1
  return notify(ctx, t("result.cache_cleared"), nil, "clear_cache")
end

local function settle(ctx, done, total)
  if not work or work.reading_catalog then return end
  local phase = sync.phase
  if phase == "cancelled" then
    return finish_work(ctx, t("result.cancelled"), nil, total and t("result.progress", { done = done, total = total }))
  end
  local counts = sync.counts
  if phase == "error" then return finish_work(ctx, t("result.failed"), sync.err or "io_error", counts_text(counts)) end
  local title
  if counts.conflicts > 0 then title = t("result.conflict_summary")
  elseif work.mode == "single" then
    if counts.renamed > 0 then title = t("result.rename_done")
    elseif counts.updated > 0 then return finish_work(ctx, t("result.downloaded"))
    elseif counts.unchanged > 0 then title = t("status.current")
    else return finish_work(ctx, t("result.failed"), "unsupported_format", counts_text(counts)) end
  else title = t("result.synced") end
  return finish_work(ctx, title, nil, counts_text(counts))
end

local function review_capacity(ctx)
  local capacity = sync.run and sync.run.capacity
  if not capacity then return end
  return popup(ctx, { mode = "capacity", title = t("confirm.capacity_title"),
    text = tn("confirm.capacity", #capacity.remove, { limit = Sync.max_files, name = capacity.remove[1].entry.name }),
    yes = t("confirm.evict"), no = t("common.back") })
end

local function show_file_menu(ctx, file)
  if busy() or not file or not sync:local_entry(file) then return end
  return popup(ctx, { mode = "file_menu", file = file, title = t("confirm.file_menu"),
    text = file.name, yes = t("confirm.delete"), no = t("common.back") })
end

local function delete_local(ctx, file)
  if busy() then return end
  work = { mode = "delete" }
  return sync:delete_local(ctx, file, function(current, ok, err)
    return finish_work(current, ok and t("result.deleted") or t("result.failed"), err)
  end)
end

function on_load(ctx)
  if ctx.budget then ctx.budget:extend() end
  tr.init(ctx)
  tab_labels = { t("files.tab"), t("files.settings_tab") }
  ui = ctx.ui:create({ focus_style = "outline" })
  local cjk_sample = utf8.char(0x4E2D)
  -- Keep cold TTF rasterization out of the startup controls and authorization copy.
  local medium = ctx.fonts.medium
  fonts = { title = ctx.fonts.large, body = medium, small = medium, path = medium,
    micro = ctx.fonts:size(15), file = ctx.fonts:size(24, cjk_sample), folder = ctx.fonts:size(30, cjk_sample) }
  S.control = math.max(S.hit, fonts.body.line_height + 2 * S.sm)
  controls = Controls.new(fonts, S)
  auth_view = AuthView.new(fonts, S, controls)
  files_view = FilesView.new(fonts, S, controls)
  logo = ctx.package:image("drive_logo")
  location = Destination.load(ctx)
  sync = Sync.new()
  sync.on_done, sync.on_capacity = settle, review_capacity
  sync.on_files = function(current)
    row_source = nil
    current:invalidate()
  end
  sync:load(ctx)
  auth:load(ctx)
  needs_auth = auth.disconnected and not auth:has_new_code()
  bind_catalog(ctx)
  sync:refresh(ctx, location)
  local first = not ctx.state.drive_sync_visited and not auth.record and not sync.manifest.exists and not catalog.loaded
  ctx.state.drive_sync_visited = true
  startup_pending, starting_storage = true, not sync:storage_ready(location)
  if not valid_drive_path then
    open_tab(ctx, "files")
    return failure(ctx, "invalid_drive_path", nil, "sync_catalog")
  end
  if first and auth:connection_error() == "oauth_code_required" then
    open_tab(ctx, "files")
    return failure(ctx, "oauth_code_required", nil, "reauth", nil, "load")
  end
  if first then return begin_auth(ctx, "files", "load") end
  return open_tab(ctx, "files")
end

function on_draw(ctx, g)
  local in_auth = screen == "auth_qr" or screen == "auth_connecting"
  if ctx.budget and (startup_pending or (in_auth and not auth_view.layout)) then ctx.budget:extend() end
  g:clear()
  local w, h = g:size()
  local width = w - 2 * S.margin
  local clock = ctx.clock:now()
  local done, total = progress()
  local count = done and string.format("%d/%s", done, total and tostring(total) or "–")
  local pointer = ctx.input and ctx.input.pointer
  ui:begin_frame(g)
  local children = controls.header(logo, tab_labels, tab_index[screen], needs_auth, count, not busy())
  local hint = controls.hint(in_auth and "auth" or (actions_return_page and "file_actions" or screen),
    pointer, width)
  if screen == "files" then
    local can_act = not pointer and not busy() and #filtered_rows(3) > 0
    files_rows = filtered_rows(actions_return_page and 3 or files_filter)
    files_page = files_view.show(children, width, h, { page = files_page, rows = files_rows, sync = sync,
      loaded = catalog.loaded, filter = files_filter, actions = actions_return_page, can_act = can_act, pointer = pointer,
      hint_height = hint.h, directory = valid_drive_path and config.directory or nil,
      date_order = clock.date_order or "ymd", date_sep = clock.date_sep or "/" })
  elseif screen == "settings" then
    SettingsView.show(children, width, fonts, controls, {
      path_error = not valid_drive_path and error_text("invalid_drive_path") or nil,
      location = location, checked_at = catalog.checked_at, count = sync:file_count(), limit = Sync.max_files,
      available = not busy(), capacity = work and sync.run and sync.run.capacity, connected = auth.record ~= nil,
    })
  elseif screen == "picker" then files_view.picker(children, width, h, picker, hint.h)
  elseif in_auth then auth_view.draw(children, width, h - hint.h - S.sm) end
  children[#children + 1] = hint
  if dialog then children = Controls.disable_inputs(children) end
  ui:column("screen", { x = 0, y = 0, w = w, h = h,
    padding = S.margin, gap = in_auth and S.sm or S.md, children = children })
  if dialog then controls.popup(ui, w, h, dialog) end
  ui:end_frame()
  if startup_pending then
    startup_pending = nil
    if not starting_storage then return end
    ctx:after(1, function(current)
      return sync:initialize(current, location, function(after, _, err)
        starting_storage = nil
        row_source = nil
        if err and not dialog then return failure(after, err) end
        after:invalidate()
      end)
    end)
  end
end

local function dismiss(ctx)
  local focus = dialog.focus
  if not focus then
    if dialog.mode == "capacity" then focus = "halt"
    elseif dialog.mode == "bulk" then focus = "bulk"
    else focus = "files" end
  end
  dialog = nil
  ui:focus(focus)
  ctx:invalidate()
end

local function toggle_file_actions(ctx)
  if actions_return_page then
    files_page, actions_return_page = actions_return_page, nil
    ui:focus("file_actions")
  elseif not (ctx.input and ctx.input.pointer) and not busy() and #filtered_rows(3) > 0 then
    actions_return_page, files_page = files_page, 1
    ui:focus("files")
  end
  ctx:invalidate()
end

local function back(ctx)
  if dialog then
    dismiss(ctx)
  elseif screen == "picker" then pick_parent(ctx)
  elseif screen == "settings" then
    open_tab(ctx, "files")
  elseif screen == "auth_qr" or screen == "auth_connecting" then
    if connecting and connecting.auth_job then connecting.auth_job:cancel() end
    connecting = nil
    open_tab(ctx, auth_return)
  elseif actions_return_page then
    toggle_file_actions(ctx)
  else return false end
  return true
end

local function confirm_choice(ctx)
  local choice = dialog
  dialog = nil
  if choice.action then
    return choice.action(ctx)
  elseif choice.mode == "capacity" then
    ui:focus("halt")
    return sync:resolve_capacity(ctx, true)
  elseif choice.mode == "file_menu" then
    return popup(ctx, { mode = "delete_local", file = choice.file, title = t("confirm.delete_title"),
      text = t("confirm.delete_body", { name = choice.file.name }), yes = t("confirm.delete") })
  elseif choice.mode == "delete_local" then
    return delete_local(ctx, choice.file)
  elseif choice.mode == "disconnect" then
    return disconnect(ctx)
  elseif choice.mode == "clear_cache" then
    return clear_cache(ctx)
  end
  return start_work(ctx, choice.mode, choice.file)
end

function on_input(ctx, event)
  if event.type == "key" and event.key == "back" then
    if event.phase == "up" then return back(ctx) end
    return dialog ~= nil or screen ~= "files" or actions_return_page ~= nil
  end
  local id, action, value = ui:handle_event(event)
  if dialog then
    if action == "activate" and id == "confirm_cancel" then dismiss(ctx)
    elseif action == "activate" and id == "confirm_yes" and
      (dialog.mode ~= "notice" or dialog.action) then confirm_choice(ctx) end
  elseif action == "change" and id == "tabs" then
    if tabs[value] then open_tab(ctx, tabs[value]) end
  elseif action == "change" and (id == "files" or id == "files_page") then
    files_page = value
  elseif action == "change" and id == "file_filter" then
    files_filter, files_page = value, 1
  elseif action == "change" and (id == "sd_entries" or id == "sd_page") then picker.page = value
  elseif action == "long_press" and id == "files" then show_file_menu(ctx, files_rows[value])
  elseif action == "activate" then
    if id == "retry_connection" and screen == "auth_qr" then connect(ctx)
    elseif id == "auth_back" or id == "picker_back" then back(ctx)
    elseif id == "reauth" and needs_auth and not busy() then begin_auth(ctx, screen, "sync", "reauthorize")
    elseif id == "sync_catalog" then start_work(ctx, "catalog")
    elseif id == "location" then open_picker(ctx, "/")
    elseif id == "disconnect" and not busy() and auth.record then
      popup(ctx, { mode = "disconnect", title = t("confirm.disconnect_title"),
        text = t("confirm.disconnect_body"), yes = t("settings.disconnect"), focus = "disconnect" })
    elseif id == "clear_cache" and not busy() then
      popup(ctx, { mode = "clear_cache", title = t("confirm.clear_cache_title"),
        text = t("confirm.clear_cache_body"), yes = t("settings.clear_cache"), focus = "clear_cache" })
    elseif id == "picker_choose" then use_destination(ctx, false)
    elseif id == "picker_default" then use_destination(ctx, true)
    elseif id == "sd_entries" then
      local entry = picker.items[value]
      if entry and entry.dir then
        open_picker(ctx, (picker.path == "/" and "" or picker.path) .. "/" .. entry.name)
      end
    elseif id == "bulk" and not busy() then
      popup(ctx, { mode = "bulk", title = t("confirm.sync_title"),
        text = t("confirm.sync_body"), yes = t("confirm.start_sync") })
    elseif id == "review_capacity" then review_capacity(ctx)
    elseif id == "file_actions" then toggle_file_actions(ctx)
    elseif id == "files" then
      if actions_return_page then show_file_menu(ctx, files_rows[value])
      else select_file(ctx, files_rows[value]) end
    elseif id == "halt" then cancel_work(ctx) end
  end
  if action and action ~= "press" then ctx:invalidate() end
  return action ~= nil
end
