local t = require("lib.tr").t
local SettingsView = {}

function SettingsView.show(children, width, fonts, controls, state)
  local label, button = controls.label, controls.button
  children[#children + 1] = label("settings_title", t("settings.title"), fonts.title, true)
  if state.path_error then
    children[#children + 1] = controls.measured_label("drive_path_error", state.path_error, fonts.small, width)
  end
  children[#children + 1] = label("dest_label", t("settings.location"), fonts.small)
  local location = button("location", state.location)
  location.font, location.enabled = fonts.file, state.available
  children[#children + 1] = location
  children[#children + 1] = label("last_check", t("settings.last_check", {
    date = state.checked_at or t("common.never"),
  }), fonts.small)
  children[#children + 1] = label("used_files", t("settings.used_files", {
    count = state.count, limit = state.limit,
  }), fonts.small)
  local disconnect = button("disconnect", t("settings.disconnect"))
  disconnect.enabled = state.available and state.connected
  local clear = button("clear_cache", t("settings.clear_cache"))
  clear.enabled = state.available
  children[#children + 1] = controls.button_group(width, disconnect, clear)
  children[#children + 1] = { kind = "spacer" }
  if state.capacity then
    children[#children + 1] = button("review_capacity", t("settings.review_capacity"), true)
  elseif state.available then
    local bulk = button("bulk", t("settings.sync_all"), true)
    bulk.enabled = not state.path_error
    children[#children + 1] = bulk
  end
end

return SettingsView
