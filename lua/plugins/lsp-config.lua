return {
  -- Mason package manager.
  --
  -- Mason is the single source of LSP servers, formatters, linters and debug adapters.
  -- The package list lives in lua/nvim-personal/tools.lua (Mason registry names).
  --
  -- mason-lspconfig.nvim is intentionally not used: its `automatic_enable` would call
  -- vim.lsp.enable() for every installed server, duplicating (and not honouring) the
  -- explicit server table below, and `ensure_installed` is covered by mason-tool-installer.
  {
    'mason-org/mason.nvim',
    dependencies = {
      'WhoIsSethDaniel/mason-tool-installer.nvim',
    },
    config = function()
      require('mason').setup {
        ui = {
          icons = {
            package_installed = '✓',
            package_pending = '➜',
            package_uninstalled = '✗',
          },
        },
      }

      require('mason-tool-installer').setup {
        ensure_installed = require('nvim-personal.tools').mason_packages,
        -- bootstrap.sh installs the list itself and waits for it; a second
        -- background install on startup would race it.
        run_on_start = vim.env.NVIM_PERSONAL_BOOTSTRAP ~= '1',
        -- The list holds Mason package names, so the lspconfig/dap name-mapping bridges are not needed.
        integrations = {
          ['mason-lspconfig'] = false,
          ['mason-null-ls'] = false,
          ['mason-nvim-dap'] = false,
        },
      }
    end,
  },

  -- Neovim LSP configuration.
  --
  -- Neovim 0.11+ deprecates the old:
  --   require('lspconfig').SERVER.setup(...)
  -- pattern.
  --
  -- Keep nvim-lspconfig installed because it still provides server defaults,
  -- but use Neovim's native vim.lsp.config() and vim.lsp.enable() APIs.
  {
    'neovim/nvim-lspconfig',
    dependencies = {
      'mason-org/mason.nvim',
      'hrsh7th/cmp-nvim-lsp',
    },
    lazy = false,
    config = function()
      local capabilities = require('cmp_nvim_lsp').default_capabilities()

      local servers = {
        ansiblels = {},
        bashls = {},
        clangd = {},
        cssls = {},
        dockerls = {},
        gopls = {},
        html = {},
        jsonls = {},
        markdown_oxide = {},
        pyright = {},
        terraformls = {},
        zls = {},

        -- Default filetypes (php only). Adding html/css/javascript would make intelephense
        -- attach to plain web files alongside html/cssls/ts_ls.
        intelephense = {},

        jdtls = {
          -- Mason's jdtls package normally provides the correct command.
          -- Override this only if you intentionally use a custom Java LSP command.
          -- cmd = { 'java-ls' },
        },

        lua_ls = {
          settings = {
            Lua = {
              diagnostics = {
                globals = { 'vim' },
              },
            },
          },
        },

        rust_analyzer = {
          settings = {
            ['rust-analyzer'] = {
              diagnostics = {
                enable = true,
              },
            },
          },
        },

        solargraph = {
          settings = {
            solargraph = {
              diagnostics = true,
            },
          },
        },

        ts_ls = {
          filetypes = {
            'typescript',
            'typescriptreact',
            'javascript',
            'javascriptreact',
          },
        },

        yamlls = {
          settings = {
            yaml = {
              schemas = {
                ['https://json.schemastore.org/github-workflow.json'] = '.github/workflows/*',
              },
            },
          },
        },
      }

      for server_name, server_config in pairs(servers) do
        server_config.capabilities = capabilities

        vim.lsp.config(server_name, server_config)
        vim.lsp.enable(server_name)
      end
    end,
  },
}

-- LSP help:
--   :help vim.lsp.buf
--   :help vim.lsp.config
--   :help vim.lsp.enable
--
-- Useful commands:
--   :LspInfo
--   :Mason
--   :checkhealth lsp
