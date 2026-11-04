return {
    "stevearc/conform.nvim",
    opts = {
        formatters_by_ft = {
            bash = { "shfmt" },
            c = { "clang-format" },
            cpp = { "clang-format" },
            css = { "prettier" },
            html = { "prettier" },
            javascript = { "biome" },
            javascriptreact = { "biome" },
            json = { "biome" },
            jsonc = { "biome" },
            lua = { "stylua" },
            markdown = { "prettier" },
            python = { "black" },
            rust = { "rustfmt" },
            sh = { "shfmt" },
            tex = { "latexindent" },
            typescript = { "biome" },
            typescriptreact = { "biome" },
            yaml = { "prettier" },
        },
        formatters = {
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
