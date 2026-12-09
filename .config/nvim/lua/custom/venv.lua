-- Tools from a project's .venv, run only once the .venv is trusted
-- (`:help vim.secure.read()`). The linter and the language server start
-- them as soon as a file opens, so a checkout that ships its own
-- .venv/bin/ruff must not get it run unasked. A .venv put on PATH before
-- nvim started, by activating it or through direnv, still runs after deny:
-- that activation was already a decision to trust it.
local M = {}

-- The .venv directories already asked about in this session.
local asked = {}

--- Whether `venv` is trusted right now. The prompt is shown once per session;
--- once it has been, later prompts are answered with (i)gnore, so vim.secure
--- only reports what its trust database holds and a later `:trust`,
--- `:trust ++deny` or `:trust ++remove` takes effect.
---@param venv string
---@return boolean
local function trusted(venv)
    local win = vim.api.nvim_get_current_win()
    local confirm = vim.fn.confirm
    -- Restored on its first call, before (v)iew opens a split whose
    -- autocommands may ask their own questions.
    vim.fn.confirm = function(...)
        vim.fn.confirm = confirm
        if asked[venv] then
            return 1
        end
        asked[venv] = true
        return confirm(...)
    end
    local ok, result = pcall(vim.secure.read, venv)
    vim.fn.confirm = confirm
    -- (v)iew opens the .venv in a split; the caller keeps working on its buffer.
    if vim.api.nvim_win_is_valid(win) then
        vim.api.nvim_set_current_win(win)
    end
    if not ok then
        error(result)
    end
    return result == true
end

--- The executable `name` from the nearest .venv above `dir`, if that .venv
--- is trusted; nil otherwise, so the caller falls back to PATH.
---@param dir string
---@param name string
---@return string?
function M.bin(dir, name)
    local root = vim.fs.root(dir, ".venv")
    if not root then
        return nil
    end
    local venv = root .. "/.venv"
    local bin = venv .. "/bin/" .. name
    if vim.fn.executable(bin) ~= 1 then
        return nil
    end
    return trusted(venv) and bin or nil
end

return M
