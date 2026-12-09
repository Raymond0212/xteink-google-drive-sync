local t = require("lib.tr").t
local Controls = {}

local ring = { {0, -12}, {12, 0}, {8, 8}, {0, 12}, {-8, 8}, {-12, 0}, {-8, -8} }

local function draw_halt(g, r, state)
  local ink = state.focused and 0 or 15
  local x, y = r.x + r.w // 2, r.y + r.h // 2
  g:rect(r.x, r.y, r.w, r.h, { fill = state.focused, radius = 8, line_width = 2 })
  for _, offset in ipairs(ring) do
    g:rect(x + offset[1] - 1, y + offset[2] - 1, 3, 3, { fill = true, color = ink })
  end
  g:rect(x - 5, y - 5, 3, 10, { fill = true, color = ink })
  g:rect(x + 2, y - 5, 3, 10, { fill = true, color = ink })
end

function Controls.new(fonts, S)
  local function label(id, text, font, bold)
    return { kind = "label", id = id, text = text, font = font or fonts.body, h = "fit", bold = bold }
  end

  local function button(id, text, primary)
    return { kind = "button", id = id, text = text, font = fonts.body, font_min = 16, emphasis = primary,
      h = S.control, radius = S.radius }
  end

  local function button_group(width, ...)
    local controls = { ... }
    local natural_width = (#controls - 1) * S.md
    for _, control in ipairs(controls) do
      control.w = math.max(S.hit, control.font:measure(control.text) + S.lg)
      natural_width = natural_width + control.w
    end
    local horizontal = natural_width <= width
    for _, control in ipairs(controls) do
      if horizontal then control.grow = 1 else control.w = nil end
    end
    return { kind = horizontal and "row" or "column", h = "fit", gap = S.md, children = controls }
  end

  local function footer(children, width, ...)
    children[#children + 1] = { kind = "spacer" }
    children[#children + 1] = button_group(width, ...)
  end

  local function measured_label(id, value, font, width, bold)
    local control = label(id, value, font, bold)
    local _, height = font:layout(value, width, 2048, { bold = bold })
    control.w, control.h = width, math.max(font.line_height, height or 0)
    control.valign = "top"
    return control
  end

  local function hint(screen, pointer, width)
    return measured_label("input_hint", t("hint." .. screen .. (pointer and ".touch" or ".keys")),
      fonts.micro, width)
  end

  local function header(logo, tab_labels, active_tab, needs_auth, progress, available)
    local app_name = label("brand", t("app.name"), fonts.title, true)
    app_name.grow = 1
    local brand = { app_name }
    if logo then
      -- Raise the visible icon slightly to align it with the title glyphs.
      table.insert(brand, 1, { kind = "stack", w = 40, h = "fit", padding = { 0, 0, 4, 0 }, children = {
        { kind = "image", id = "drive_logo", source = logo, w = 40, h = 40 },
      } })
    end
    if active_tab then
      if progress then
        brand[#brand + 1] = label("sync_progress", progress, fonts.small)
        brand[#brand + 1] = { kind = "region", id = "halt", w = S.control, h = S.control, draw = draw_halt }
      else
        local control = needs_auth and button("reauth", t("settings.reauth"), true) or
          button("sync_catalog", t("settings.sync"))
        control.enabled = available
        control.w = math.max(S.hit, control.font:measure(control.text) + S.lg)
        brand[#brand + 1] = control
      end
    end
    local children = { { kind = "row", id = "heading", h = S.control, gap = S.sm,
      align_items = "center", children = brand } }
    if active_tab then
      children[#children + 1] = { kind = "tabs", id = "tabs", items = tab_labels, value = active_tab,
        h = S.control, font = fonts.small, border = false, selected_style = "underline" }
    end
    return children
  end

  local function popup(ui, w, h, dialog)
    local dialog_width = math.min(S.dialog_w, w - 2 * S.margin)
    local inner = dialog_width - 2 * S.lg
    local cancel = button("confirm_cancel", dialog.no or t("common.cancel"))
    local confirm = button("confirm_yes", dialog.yes or t("common.confirm"), true)
    local buttons
    if dialog.mode == "notice" and not dialog.action then
      buttons = button_group(inner, button("confirm_cancel", t("common.ok"), true))
    else
      buttons = button_group(inner, cancel, confirm)
    end
    local children = { measured_label("confirm_title", dialog.title, fonts.title, inner, true) }
    if dialog.text and dialog.text ~= "" then
      children[#children + 1] = measured_label("confirm_note", dialog.text, fonts.path, inner)
    end
    children[#children + 1] = buttons
    ui:stack("popup", { x = 0, y = 0, w = w, h = h, align_items = "center", justify_items = "center",
      children = { { kind = "column", w = dialog_width, h = "fit", gap = S.md, padding = S.lg,
        background = 0, border = true, radius = S.radius_lg, line_width = S.line, children = children } } })
  end

  return { label = label, button = button, button_group = button_group, footer = footer,
    measured_label = measured_label, hint = hint, header = header, popup = popup }
end

local focusable = { button = true, tabs = true, list = true, pager = true, region = true }

function Controls.disable_inputs(children)
  local result = {}
  for i, child in ipairs(children) do
    if focusable[child.kind] or child.children then
      local copy = {}
      for key, value in pairs(child) do copy[key] = value end
      if focusable[child.kind] then copy.enabled = false end
      if child.children then copy.children = Controls.disable_inputs(child.children) end
      result[i] = copy
    else
      result[i] = child
    end
  end
  return result
end

return Controls
