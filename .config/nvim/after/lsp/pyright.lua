-- The project's pinned pyright from the nearest trusted .venv, so the editor
-- reports what `uv run pyright` reports; the one on PATH otherwise. A running
-- client keeps its binary, so a `:trust` change reaches it at `:lsp restart`.
return {
    cmd = function(dispatchers, config)
        local name = "pyright-langserver"
        local venv = require("custom.venv")
        local bin = config.root_dir and venv.bin(config.root_dir, name) or name
        return vim.lsp.rpc.start(
            { bin, "--stdio" },
            dispatchers,
            { cwd = config.root_dir }
        )
    end,
}
