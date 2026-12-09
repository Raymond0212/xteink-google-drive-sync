local t = require("lib.tr").t
local AuthView = {}

function AuthView.new(fonts, S, controls)
  local view = {}
  local measured_label, button = controls.measured_label, controls.button
  local footer, button_group = controls.footer, controls.button_group
  local connecting, qr, qr_has_credentials, auth_notice, can_retry, code_required

  function view.show_qr(image, includes_credentials, notice, retry, needs_code)
    connecting, view.layout = false, nil
    qr, qr_has_credentials, auth_notice, can_retry = image, includes_credentials, notice, retry
    code_required = needs_code
  end

  function view.show_connecting()
    connecting, view.layout = true, nil
  end

  function view.draw(children, width, height)
    if not view.layout or view.layout.width ~= width or view.layout.height ~= height then
      local title = measured_label("auth_title", t("auth.title"), fonts.big, width, true)
      local content = { title }
      if connecting then
        content[#content + 1] = measured_label("oauth_status", t("auth.connecting"), fonts.small, width)
        footer(content, width, button("auth_back", t("common.back")))
      else
        local instruction = qr and t(qr_has_credentials and "auth.qr_authorize" or "auth.qr_credentials") or t("auth.qr_failed")
        local copy = { measured_label("phone", instruction, fonts.small, width) }
        if qr and qr_has_credentials then
          copy[#copy + 1] = measured_label("qr_private", t("auth.qr_private"), fonts.small, width)
        end
        if not code_required then
          copy[#copy + 1] = measured_label("oauth_steps", t("auth.code_entry"), fonts.small, width)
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
