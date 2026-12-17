set columns=155 lines=50
let job=jobstart([$TELESCOPE_SHIP_REMOTE], {'rpc':v:true,'on_stderr': {j,r,e -> writefile(r,$TELESCOPE_SHIP_ERRORS,'a')}})
try
 call assert_equal(0,wait(2000,{->exists('g:telescope_ship_channel')},10))
 call assert_equal(job,g:telescope_ship_channel)
 call setline(1, ['alpha','Beta note','gamma','seventh sentinel'])
 let c=rpcrequest(job, 'telescope.open','current_buffer_fuzzy_find',{'initial_mode':'normal','sorting_strategy':'ascending'})
 call assert_equal(4,c.count)
 call assert_equal(4,c.matches)
 call assert_equal('alpha',c.entry)
 call assert_equal(c.prompt, bufnr(''))
 call feedkeys("j",'xt')
 call assert_equal('Beta note',rpcrequest(job,'telescope.state').entry)
 call feedkeys("\<Tab>",'xt')
 call assert_equal(1,rpcrequest(job,'telescope.state').marked)
 call setline(1, '> sentinel')
 let c=rpcrequest(job,'telescope.state')
 call assert_equal('sentinel',c.query)
 call assert_true(c.matches>0)
 call assert_equal('seventh sentinel',c.entry)
 call feedkeys("\<CR>",'xt')
 call assert_equal(0,wait(2000,{->len(nvim_list_wins())==1},5))
 call assert_equal(0,wait(1000,{->line('.')==4},5))
 let d=tempname()
 call mkdir(d)
 call writefile(['alpha'],d.'/alpha')
 call writefile(['bravo'],d.'/bravo')
 call writefile(['hidden'],d.'/.hidden')
 call writefile(['charlie'],d.'/charlie # 100%.txt')
 call writefile(['invalid'],d."/invalid\xff")
 let c=rpcrequest(job,'telescope.open','find_files',{'cwd':d,'initial_mode':'normal','hidden':v:true})
 call assert_equal(0,wait(2000,{->get(rpcrequest(g:job,'telescope.state'),'loaded',0)},10))
 let c=rpcrequest(job,'telescope.state')
 call assert_equal(5,c.count)
 call setline(1, '> charlie')
 let c=rpcrequest(job,'telescope.state')
 call assert_true(c.matches>0)
 call assert_equal('charlie # 100%.txt',c.entry)
 call assert_equal(0,wait(1000,{->getbufline(g:c.preview,1,'$')==['charlie']},5))
 set columns=95
 doautocmd VimResized
 let c=rpcrequest(job,'telescope.state')
 call assert_equal(0,c.preview)
 set columns=160
 doautocmd VimResized
 let c=rpcrequest(job,'telescope.state')
 call assert_true(c.preview>0)
 call feedkeys("\<CR>",'xt')
 call assert_equal(0,wait(1500,{->getline(1)=='charlie'},5))
 call assert_equal(d.'/charlie # 100%.txt',expand('%:p'))
 execute 'Telescope find_files initial_mode=normal cwd='.d
 call assert_equal(0,wait(1500,{->&filetype=='TelescopePrompt'},5))
 call assert_equal(0,wait(1500,{->len(maparg('<CR>','n'))>0},10))
 call setline(1,'> invalid')
 call assert_equal(0,wait(1500,{->get(rpcrequest(g:job,'telescope.state'),'entry','')=~'^invalid'},10))
 call feedkeys("\<CR>",'xt')
 call assert_equal(0,wait(1500,{->getline(1)=='invalid'},5))
 call assert_equal(d."/invalid\xff",expand('%:p'))
catch
 call add(v:errors,v:exception.' at '.v:throwpoint)
finally
 if exists("d") | call delete(d,"rf") | endif
 if jobwait([job],0)[0]==-1
  call rpcnotify(job,'telescope.quit')
  call assert_equal([0],jobwait([job],3000))
 endif
endtry
if len(v:errors)
 echo string(v:errors)
 cquit
endif
echom 'PASS: pure Ship RPC current-buffer + file picker, asynchronous results, resize, edit raw paths'
qa!
