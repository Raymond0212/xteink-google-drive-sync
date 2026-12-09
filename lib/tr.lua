local M = {}
local i18n

function M.init(ctx)
  i18n = ctx.i18n
end

function M.t(key, params)
  return i18n:t(key, params)
end

function M.tn(key, n, params)
  params = params or {}
  params.n = n
  return M.t(key .. (n == 1 and ".one" or ".other"), params)
end

return M
