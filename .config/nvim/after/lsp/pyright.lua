-- The project's pinned pyright from the nearest .venv, so the editor reports
-- what `uv run pyright` reports; the one on PATH otherwise.
return {
    cmd = function(dispatchers, config)
        local root = config.root_dir and vim.fs.root(config.root_dir, ".venv")
        local bin = root and root .. "/.venv/bin/pyright-langserver"
        if not (bin and vim.fn.executable(bin) == 1) then
            bin = "pyright-langserver"
        end
        return vim.lsp.rpc.start(
            { bin, "--stdio" },
            dispatchers,
            { cwd = config.root_dir }
        )
    end,
}
