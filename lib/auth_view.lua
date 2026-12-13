local t = require("lib.tr").t
local AuthView = {}

function AuthView.new(fonts, S, controls)
  local view = {}
  local measured_label, button = controls.measured_label, controls.button
  local footer, button_group = controls.footer, controls.button_group
  local connecting, qr, qr_has_credentials, auth_notice, can_retry

  function view.show_qr(image, includes_credentials, notice, retry)
    connecting, view.layout = false, nil
    qr, qr_has_credentials, auth_notice, can_retry = image, includes_credentials, notice, retry
  end

  function view.show_connecting()
    connecting, view.layout = true, nil
  end

  function view.draw(children, width, height)
    if not view.layout or view.layout.width ~= width or view.layout.height ~= height then
      local title = measured_label("auth_title", t("auth.title"), fonts.title, width, true)
      local content = { title }
      if connecting then
        content[#content + 1] = measured_label("oauth_status", t("auth.connecting"), fonts.small, width)
        footer(content, width, button("auth_back", t("common.back")))
      else
        local copy
        if qr then
          copy = {
            measured_label("phone", t("auth.qr_authorize"), fonts.small, width),
            measured_label("oauth_code", t("auth.qr_copy_code"), fonts.small, width),
            measured_label("oauth_steps", t("auth.code_entry"), fonts.small, width),
          }
          if qr_has_credentials then
            copy[#copy + 1] = measured_label("qr_private", t("auth.qr_private"), fonts.small, width)
          end
        else
          copy = { measured_label("phone", t("auth.qr_failed"), fonts.small, width) }
        end
        if auth_notice then copy[#copy + 1] = measured_label("qr_notice", auth_notice, fonts.small, width) end
        local back_button = button("auth_back", t("common.back"))
        local retry_button = button("retry_connection", t("auth.retry"), true)
        local actions = not can_retry and button_group(width, back_button) or
          button_group(width, back_button, retry_button)
        local controls_height = actions.kind == "row" and S.control or (#actions.children * (S.control + S.md) - S.md)
        local available = height - 2 * S.margin - S.control - title.h - controls_height - (#copy + 4) * S.sm
        for _, row in ipairs(copy) do available = available - row.h end
        if qr then
          local size = math.max(1, math.min(width, qr.width, available))
          content[#content + 1] = { kind = "row", id = "qr_row", h = size,
            justify_content = "center", children = {
              { kind = "image", id = "qr", source = qr, w = size, h = size }
            } }
        end
        for _, row in ipairs(copy) do content[#content + 1] = row end
        content[#content + 1] = { kind = "spacer" }
        content[#content + 1] = actions
      end
      view.layout = { width = width, height = height, content = content }
    end
    for _, control in ipairs(view.layout.content) do children[#children + 1] = control end
  end

  return view
end

return AuthView
