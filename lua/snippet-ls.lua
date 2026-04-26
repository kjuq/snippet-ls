---@alias snippet_ls.word (fun():string)|string|string[]

---@alias snippet_ls.snippet snippet_ls.word[]

local M = {}
local config = {
	snippet_path = 'snippet',
}

---@param word snippet_ls.word
---@return string
local function create_word(word)
	if type(word) == 'string' then
		return word
	elseif type(word) == 'function' then
		return word()
	elseif type(word) == 'table' then
		return table.concat(word, '\n')
	end
	vim.notify('Invalid word was given', vim.log.levels.WARN)
	return ''
end

---@return snippet_ls.snippet[]
local function get_snips_by_ft(filetype)
	local ftsnippets = require(config.snippet_path)

	local snips = {}
	snips = vim.tbl_deep_extend('error', snips, ftsnippets.all)
	if filetype and ftsnippets[filetype] then
		snips = vim.tbl_deep_extend('error', snips, ftsnippets[filetype])
	end
	return snips
end

-- A function to select snippets using `vim.ui.select`
function M.select()
	local colpos = vim.api.nvim_win_get_cursor(0)[2] + 1 -- zero-indexed
	local linesize = #vim.api.nvim_get_current_line()
	local mode = vim.api.nvim_get_mode().mode:sub(1, 1)
	local snippets = get_snips_by_ft(vim.bo.filetype)
	local candidates = {}
	for trigger, _ in pairs(snippets) do
		candidates[#candidates + 1] = trigger
	end
	vim.ui.select(candidates, {
		prompt = 'Select snippet:',
		format_item = function(item)
			return item
		end,
	}, function(choice)
		local word = choice and create_word(snippets[choice]) or nil
		if not word then
			if mode == 'n' then
				return
			end
			local opts = (linesize < colpos) and { bang = true } or {}
			vim.cmd.startinsert(opts)
			return
		end
		-- Expand a snippet
		if linesize < colpos then -- At the end of a line
			vim.cmd.startinsert({ bang = true })
		else
			if colpos > 1 then -- At the middle of a line
				vim.api.nvim_feedkeys('l', 'x', true)
			end
			vim.cmd.startinsert()
		end
		vim.snippet.expand(word)
	end)
end

local function generate_complete_item(label, body)
	return {
		-- detail = desc or 'User Snippet',
		label = label,
		kind = vim.lsp.protocol.CompletionItemKind.Snippet,
		documentation = {
			value = body,
			kind = vim.lsp.protocol.MarkupKind.Markdown,
		},
		-- insertTextFormat = vim.lsp.protocol.InsertTextFormat.PlainText,
		insertTextFormat = vim.lsp.protocol.InsertTextFormat.Snippet,
		insertText = body,
		-- sortText = '000000000_' .. label, -- Omnifunc does not support `sortText`
		filterText = label,
	}
end

---@param params table: The completion parameters from LSP
---@return table: A table containing completion results formatted for LSP
local function get_lsp_snippets(params)
	local completion_results = {
		isIncomplete = false,
		items = {},
	}
	local bufnr = 0
	local col = params.position and params.position.character
	local row = params.position and params.position.line
	if not (col and row) then
		vim.notify('Snippet server could not obtain cursor position', vim.log.levels.ERROR)
		return completion_results
	end

	local line = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, true)[1]
	local before_cursor = vim.fn.strcharpart(line, 0, col)

	-- 空行または空白のみの場合は補完候補を返さない
	if before_cursor:match('^%s*$') then
		return completion_results
	end

	-- 最低限のトリガー文字数を設定(例: 2文字以上)
	local minletter = 3
	local trigger_word = before_cursor:match('%w+$') or ''
	if #trigger_word < minletter then
		return completion_results
	end
	for label, body in pairs(get_snips_by_ft(vim.bo.filetype)) do
		table.insert(completion_results.items, generate_complete_item(label, create_word(body)))
	end
	return completion_results
end

---@return function: A function that creates a new server instance
-- https://gist.github.com/DimitrisDimitropoulos/f8c8b13a50994d30296fc190c8004e60
local function new_server()
	local function server(dispatchers)
		local closing = false
		local srv = {}
		srv.request = vim.schedule_wrap(function(method, params, handler)
			if method == 'initialize' then
				handler(nil, {
					capabilities = {
						completionProvider = {},
					},
				})
			elseif method == 'textDocument/completion' then
				handler(nil, get_lsp_snippets(params))
			elseif method == 'shutdown' then
				handler(nil, nil)
			end
		end)
		function srv.notify(method, _)
			if method == 'exit' then
				dispatchers.on_exit(0, 15)
			end
		end
		function srv.is_closing()
			return closing
		end
		function srv.terminate()
			closing = true
		end
		return srv
	end
	return server
end

---@param opts table
function M.setup(opts)
	config = vim.tbl_deep_extend('keep', opts or {}, config)
	vim.lsp.config('snippet', {
		name = 'kjuq_snippet_ls',
		cmd = new_server(),
	})
	vim.lsp.enable('snippet')
end

return M
