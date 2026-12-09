-- A project's own Prettier config, searched upward but never in $HOME:
-- ~/.prettierrc only sets the Markdown style and must not switch every
-- project under it from Biome to Prettier.
local prettier_configs = {
    ".prettierrc",
    ".prettierrc.json",
    ".prettierrc.yaml",
    ".prettierrc.yml",
    ".prettierrc.json5",
    ".prettierrc.toml",
    ".prettierrc.js",
    ".prettierrc.mjs",
    ".prettierrc.cjs",
    "prettier.config.js",
    "prettier.config.mjs",
    "prettier.config.cjs",
}

local prettier_or_biome =
    { "prettier_project", "biome", stop_after_first = true }

return {
    "stevearc/conform.nvim",
    opts = {
        formatters_by_ft = {
            bash = { "shfmt" },
            c = { "clang-format" },
            cpp = { "clang-format" },
            css = { "prettier" },
            html = { "prettier" },
            javascript = prettier_or_biome,
            javascriptreact = prettier_or_biome,
            json = prettier_or_biome,
            jsonc = prettier_or_biome,
            lua = { "stylua" },
            markdown = { "prettier" },
            python = { "black" },
            rust = { "rustfmt" },
            sh = { "shfmt" },
            tex = { "latexindent" },
            typescript = prettier_or_biome,
            typescriptreact = prettier_or_biome,
            yaml = { "prettier" },
        },
        formatters = {
            prettier_project = {
                inherit = "prettier",
                condition = function(_, ctx)
                    return #vim.fs.find(prettier_configs, {
                        path = ctx.dirname,
                        upward = true,
                        stop = vim.env.HOME,
                    }) > 0
                end,
            },
            -- The project's pinned black from the nearest trusted .venv, else PATH.
            black = {
                command = function(_, ctx)
                    return require("custom.venv").bin(ctx.dirname, "black")
                        or "black"
                end,
            },
            latexindent = {
                prepend_args = {
                    "-m",
                    "-l",
                    vim.fn.expand("~/.latexindent.yaml"),
                },
            },
        },
        format_on_save = function(bufnr)
            if vim.g.disable_autoformat or vim.b[bufnr].disable_autoformat then
                return
            end
            local name = vim.api.nvim_buf_get_name(bufnr)
            if name:find("/repos/rpki%-environment%-dashboard/") then
                return
            end
            return { lsp_format = "fallback" }
        end,
    },
}
