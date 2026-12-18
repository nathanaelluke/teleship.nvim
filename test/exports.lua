-- Compare all named exports before setup or mock extensions can change them.
-- Only the upstream file list is shared. Each process loads its own modules.
local directory = vim.env.UPSTREAM_DIR .. "/lua/"
local out = {}
for _, path in ipairs(vim.fn.globpath(directory, "telescope/**/*.lua", false, true)) do
  local name = path:sub(#directory + 1, -5):gsub("/", "."):gsub("%.init$", "")
  local module = require(name)
  local fields = {}
  if type(module) == "table" then
    for k, v in pairs(module) do
      if type(k) == "string" then
        fields[k] = type(v)
      end
    end
  else
    fields["<module>"] = type(module)
  end
  out[name] = fields
end
assert((debug.getinfo(require("telescope").setup, "S").what == "C") == (vim.env.PARITY_KIND == "native"))
vim.fn.writefile({ vim.json.encode(out) }, vim.env.PARITY_OUT)
