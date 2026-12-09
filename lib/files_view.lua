local t = require("lib.tr").t
local FilesView = {}

function FilesView.new(fonts, S, controls)
  local label, button, footer = controls.label, controls.button, controls.footer

  local function row_options(font, color, bold, align)
    return { font = font, overflow = "ellipsis", wrap = "none", color = color, bold = bold, align = align }
  end

  local function display_date(value, compact, date_order, date_sep)
    if type(value) ~= "string" then return tostring(value) end
    local year, month, day, time = value:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)[T ](%d%d:%d%d)")
    if not year then return value end
    local parts = { y = year, m = month, d = day }
    local order = compact and date_order:gsub("y", "") or date_order
    local date = {}
    for part in order:gmatch(".") do date[#date + 1] = parts[part] end
    return table.concat(date, date_sep) .. " " .. time
  end

  local function two_line_height(detail_font, padding)
    return fonts.file.line_height + S.xs + detail_font.line_height + 2 * padding
  end

  local function draw_two_line_row(g, r, state, title, detail, detail_font, status, present)
    local patterned = present and g.pattern
    local inverted = state.selected or (present and (state.focused or not patterned))
    local ink = inverted and 0 or 15
    local x, w = r.x + S.md, r.w - 2 * S.md
    local y = r.y + (r.h - fonts.file.line_height - S.xs - detail_font.line_height) // 2
    local top, height = r.y + S.xs, r.h - 2 * S.xs
    if inverted then
      g:rect(r.x, top, r.w, height, { fill = true, color = 15, radius = S.radius })
      if present and state.focused and not patterned then
        g:rect(r.x, r.y, r.w, r.h, { radius = S.radius, line_width = S.line })
      end
    elseif patterned then
      g:pattern(r.x, top, r.w, height, { kind = "dot", density = 12 })
      g:rect(r.x + S.xs, top + S.xs, S.xs, height - 2 * S.xs, { fill = true })
    elseif state.focused then
      g:rect(r.x, top, r.w, height, { radius = S.radius, line_width = S.line })
    end
    local title_width = w
    if status then
      local width = math.min(fonts.small:measure(status) + S.xs, w // 2)
      title_width = w - width - S.sm
      g:text_box(x + w - width, y, width, fonts.file.line_height, status, row_options(fonts.small, ink, false, "right"))
    end
    g:text_box(x, y, title_width, fonts.file.line_height, title, row_options(fonts.file, ink, true))
    g:text_box(x, y + fonts.file.line_height + S.xs, w, detail_font.line_height,
      detail, row_options(detail_font, ink))
    if not present and not state.selected and not state.focused then
      g:rect(x, r.y + r.h - 1, w, 1, { fill = true })
    end
  end

  local status_keys = {
    current = "status.current", missing = "status.missing", changed = "status.changed",
    unavailable = "status.unavailable", conflict = "status.conflict",
  }

  local function file_dates(downloaded, modified, compact, order, sep)
    if downloaded then
      return t(modified and "files.dates" or "files.dates_unknown", {
        downloaded = display_date(downloaded, compact, order, sep), modified = modified and display_date(modified, compact, order, sep),
      })
    end
    return modified and t("files.modified", { modified = display_date(modified, compact, order, sep) }) or t("files.modified_unknown")
  end

  local function show(children, width, height, state)
    local sync = state.sync
    local directory = state.directory
    local title = (not directory or directory == "/") and t("files.my_drive") or
      (directory:match("[^/]+$") or t("files.tab"))
    local heading = controls.measured_label("folder_title", title, fonts.folder, width, true)
    children[#children + 1] = heading
    local filter
    if state.actions then
      filter = label("files_action_prompt", t("files.actions_choose"), fonts.small)
      filter.h = S.control
    else
      filter = { kind = "tabs", id = "file_filter", h = S.control, value = state.filter, font = fonts.small,
        border = false, selected_style = "underline",
        items = { t("files.filter_all"), t("files.filter_missing"), t("files.filter_saved") } }
    end
    children[#children + 1] = filter
    local actions
    if state.actions or not state.pointer then
      actions = button("file_actions", t(state.actions and "common.back" or "confirm.file_menu"))
      actions.enabled = state.actions or state.can_act
    end
    local count = #state.rows
    if count == 0 then
      local empty_key = not state.loaded and "files.no_catalog" or
        (state.filter == 1 and not state.actions and "files.empty" or "files.empty_filter")
      children[#children + 1] = label("empty", t(empty_key))
      if actions then footer(children, width, actions)
      else children[#children + 1] = { kind = "spacer" } end
      return 1
    end
    local row_h = two_line_height(fonts.micro, S.sm)
    local available = height - 2 * S.margin - 3 * S.control - 6 * S.md - heading.h - state.hint_height
    local rows = math.max(1, available // row_h)
    if actions or count > rows then
      rows = math.max(1, (available - S.control - S.md) // row_h)
    end
    local pages = (count + rows - 1) // rows
    local page = math.min(state.page, pages)
    children[#children + 1] = { kind = "list", id = "files", h = math.min(count, rows) * row_h, row_h = row_h,
      count = count, page = page, draw = function(g, r, index, st)
        local file = state.rows[index]
        if not file then return end
        if file.folder then return draw_two_line_row(g, r, st, file.name, t("common.folder"), fonts.micro) end
        local status = sync:state(file)
        local present = sync:local_entry(file)
        if not present and file.size and file.size > sync.max_bytes then status = "unavailable" end
        local saved = present and present.downloaded_at
        local times = file_dates(saved, file.modifiedTime, false, state.date_order, state.date_sep)
        if fonts.micro:measure(times) > r.w - 2 * S.md then
          times = file_dates(saved, file.modifiedTime, true, state.date_order, state.date_sep)
        end
        return draw_two_line_row(g, r, st, file.name, times, fonts.micro,
          status_keys[status] and t(status_keys[status]), present ~= nil)
      end }
    children[#children + 1] = { kind = "spacer" }
    if pages > 1 then
      local pager = { kind = "pager", id = "files_page", h = S.control, page = page, pages = pages }
      if actions then
        actions.w = math.min(width - 2 * S.control - S.md, actions.font:measure(actions.text) + S.lg)
        pager.grow = 1
        children[#children + 1] = { kind = "row", h = S.control, gap = S.md, children = { pager, actions } }
      else children[#children + 1] = pager end
    elseif actions then children[#children + 1] = actions end
    return page
  end

  local function picker(children, width, height, state, hint_height)
    local measured = controls.measured_label
    local title = measured("sd_title", t("picker.title"), fonts.title, width, true)
    local path = measured("sd_current", t("picker.current", { path = state.path }), fonts.path, width)
    children[#children + 1] = title
    children[#children + 1] = path
    local root = state.path == "/"
    local target = not root and measured("sd_result", t("picker.save_to", { path = state.path .. "/google-drive" }),
      fonts.path, width)
    local actions = controls.button_group(width, button("picker_back", root and t("common.cancel") or t("picker.parent")),
      button(root and "picker_default" or "picker_choose", root and t("picker.default") or t("picker.choose"), true))
    local actions_height = actions.kind == "row" and S.control or 2 * S.control + S.md
    local row_h = two_line_height(fonts.small, S.md)
    local available = height - 2 * S.margin - S.control - 6 * S.md - title.h - path.h - actions_height - hint_height
    if target then available = available - target.h - S.md end
    local rows = math.max(1, math.min(4, available // row_h))
    local count = #state.items
    if count > rows then
      rows = math.max(1, math.min(rows, (available - S.control - S.md) // row_h))
    end
    local pages = math.max(1, (count + rows - 1) // rows)
    state.page = math.min(state.page, pages)
    children[#children + 1] = { kind = "list", id = "sd_entries", h = row_h * math.max(1, math.min(rows, count)),
      row_h = row_h, count = count, page = state.page, draw = function(g, r, index, st)
        local entry = state.items[index]
        if entry then
          draw_two_line_row(g, r, st, entry.name, entry.dir and t("common.folder") or t("common.file"),
            fonts.small, entry.dir and "›" or nil)
        end
      end }
    if pages > 1 then
      children[#children + 1] = { kind = "pager", id = "sd_page", h = S.control, page = state.page, pages = pages }
    end
    if target then children[#children + 1] = target end
    children[#children + 1] = { kind = "spacer" }
    children[#children + 1] = actions
  end

  return { show = show, picker = picker }
end

return FilesView
