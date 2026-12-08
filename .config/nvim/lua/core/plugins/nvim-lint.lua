return {
    "mfussenegger/nvim-lint",
    event = { "BufReadPre", "BufNewFile" },
    config = function()
        local lint = require("lint")

        local shellcheck = lint.linters.shellcheck
        shellcheck.args = {
            "-x",
            "--format=gcc",
        }

        -- The project's pinned ruff from the nearest .venv, else PATH.
        lint.linters.ruff.cmd = function()
            local dir = vim.fs.dirname(vim.api.nvim_buf_get_name(0))
            local root = vim.fs.root(dir, ".venv")
            local bin = root and root .. "/.venv/bin/ruff"
            if bin and vim.fn.executable(bin) == 1 then
                return bin
            end
            return "ruff"
        end

        lint.linters_by_ft = {
            python = { "ruff" },
            c = { "clangtidy" },
            cpp = { "clangtidy" },
            bash = { "shellcheck" },
            sh = { "shellcheck" },
            javascript = { "biomejs" },
            javascriptreact = { "biomejs" },
            typescript = { "biomejs" },
            typescriptreact = { "biomejs" },
        }
    end,
}
