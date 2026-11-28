-- Installed 32-bit ImGui, CPU-only. This does not start GTA or write game files.
local src=debug.getinfo(1,'S').source:sub(2):gsub('\\','/')
local tests=assert(src:match('^(.*[/])'));local release=tests..'../'
local game=assert(os.getenv('LOCALAPPDATA'), 'LOCALAPPDATA required')..'/Exsellent Launcher/game/'
getWorkingDirectory=function()return game..'MoonLoader'end
package.path=release..'moonloader/lib/?.lua;'..game..'MoonLoader/lib/?.lua;'..package.path
package.cpath=game..'MoonLoader/lib/?.dll;'..package.cpath
local ffi=require 'ffi';local im=require 'mimgui.imgui'
for field,prefix in pairs{HoveredFlags='ImGuiHoveredFlags_',Cond='ImGuiCond_',WindowFlags='ImGuiWindowFlags_',Col='ImGuiCol_',
    StyleVar='ImGuiStyleVar_',MouseCursor='ImGuiMouseCursor_',InputTextFlags='ImGuiInputTextFlags_',DrawCornerFlags='ImDrawCornerFlags_'}do
    im[field]=setmetatable({},{__index=function(_,key)return im.lib[prefix..key]end})
end
im.new={char=setmetatable({},{__index=function(_,n)return ffi.typeof('char['..n..']')end}),
    int=function(v)return ffi.new('int[1]',v)end,float=function(v)return ffi.new('float[1]',v)end,bool=function(v)return ffi.new('bool[1]',v)end}
local ctx=im.CreateContext(nil);local guiIo=im.GetIO();guiIo.IniFilename=nil;guiIo.LogFilename=nil;guiIo.DeltaTime=1/60
guiIo.Fonts:AddFontFromFileTTF('C:/Windows/Fonts/segoeui.ttf',16,nil,guiIo.Fonts:GetGlyphRangesCyrillic())
local bold=guiIo.Fonts:AddFontFromFileTTF('C:/Windows/Fonts/segoeuib.ttf',18,nil,guiIo.Fonts:GetGlyphRangesCyrillic())
local pixels,w,h=ffi.new('unsigned char*[1]'),ffi.new('int[1]'),ffi.new('int[1]');guiIo.Fonts:GetTexDataAsRGBA32(pixels,w,h,nil)

local model=require 'pa26_bindings';local core=require 'pa26_core';local Studio=require 'pa26_studio'
local platform=require 'pa26_update_platform';local module=require 'pa26_updater'
local checks,frames=0,0
local function check(v,why)checks=checks+1;assert(v,why)end
local fake=tests..'update-sandbox/native-юникод & path/game/MoonLoader'
local lfs=require 'lfs'
local parent=tests..'update-sandbox';lfs.mkdir(parent)
local pieces={'native-юникод & path','game','MoonLoader','resource','pa26','updater'}
local cursor=parent
-- Native wide filesystem creates the non-ASCII branch; the protocol helper
-- must work even when the ANSI Lua io functions cannot represent the path.
local p=assert(platform.new(fake))
for _,part in ipairs(pieces)do cursor=cursor..'/'..part;assert(p:mkdir(cursor))end
local f=assert(io.open(release..'moonloader/resource/pa26/updater/pa26-update.ps1','rb'));local helper=f:read('*a');f:close()
assert(p:write(p.ml..'\\resource\\pa26\\updater\\pa26-update.ps1',helper))
local message='Проверка сохранения: заметки и бинды.'
assert(p:write(p.ml..'\\native-данные.txt',message));check(p:read(p.ml..'\\native-данные.txt',1024)==message,'UTF-16 filesystem bridge')
local request='{"product":"police-assistant-2026","moonloader":"'..p.ml:gsub('\\','\\\\')..'","repository":"","include_prerelease":false,"timeout_seconds":1,"approved":false}'
local job=assert(p:start('Check',request));local json
ffi.cdef 'void __stdcall Sleep(unsigned long);';local kernel=ffi.load('kernel32')
for _=1,500 do json=p:poll(job);if json and json:find('invalid_repository',1,true)then break end;kernel.Sleep(20)end
local receipt=json and json:match('"message"%s*:%s*"([%w_]+)"')or 'no status'
check(json and json:find('invalid_repository',1,true),'real hidden helper process and receipt handshake · '..receipt)
check(not p:exists(p.ml..'\\pa26-update.pending'),'empty source never stages runtime replacement')
check(p:read(p.ml..'\\native-данные.txt',1024)==message,'helper preserves existing files')
local studio=Studio.new(im,ffi,model.defaults(core.defaults()),function()return 1000 end)
studio.buttonFont=bold
local updateUi=require 'pa26_update_ui'
local themes=require 'pa26_theme'
local menu=require 'pa26_menu'
local seen,pills,notesChild,sanitized,notesWrapped
local stack={};local ui={push=function(fn)stack[#stack+1]=fn end,finish=function()assert(table.remove(stack))()end,
    text=function(t)
        if t:find('Примечание выпуска',1,true)then sanitized=not t:find('[%z\1-\8\11\12\14-\31\127]')end
        im.PushTextWrapPos(0);im.TextUnformatted(t);im.PopTextWrapPos()
    end}
local phasePill=menu.statusPill
menu.statusPill=function(im,ui,text,tone,...)
    pills[#pills+1]={text,tone}
    return phasePill(im,ui,text,tone,...)
end
for _,widget in ipairs({'Button','Checkbox','InputText','SliderInt'})do
    local original=im[widget]
    im[widget]=function(label,...)
        local answer=original(label,...)
        local id=label:match('##([%w%-]+)$')
        if id then
            local rect=im.GetItemRectMin()
            check(not seen[id],'Duplicate updater widget ##'..id)
            seen[id]={x=rect.x,y=rect.y}
        end
        return answer
    end
end
local beginChild=im.BeginChild
im.BeginChild=function(label,size,...)
    if label=='##updates-release-notes'then
        notesWrapped=true
        check(size.y<=132,'Long release notes must stay bounded')
    end
    local result=beginChild(label,size,...)
    if label=='##updates-release-notes'then notesChild={visible=result,y=im.GetWindowPos().y}end
    return result
end
local baseFields={'updates-enabled','updates-repository','updates-on-start','updates-prerelease','updates-progress-window','updates-timeout'}
local longNotes=string.rep('Примечание выпуска · проверка переноса строки.\n',36)..'\0Проверка'
local samples={
    {phase='idle',text='Готов к проверке',tone='muted',check=true},
    {phase='available',text='Доступна PA 0.99.0',tone='safe',check=true,download=true,notes=longNotes},
    {phase='available',text='Доступна PA 0.99.0',tone='safe',check=true,download=true,notes='Примечание выпуска.'},
    {phase='waiting',text='Готово · закройте GTA для установки',tone='warn',cancel=true,message='downloaded_close_game'},
    {phase='error',text='Обновление остановлено',tone='alert',check=true,message='network_error'},
    {text='Помощник обновления недоступен.',tone='alert'},
}
local publicAuthor={status='Готово к проверке авторских наборов.',start=function()error('Rendering must not start a download')end}
local cb={save=function()error('native UI test must not save user data')end}
for _,theme in ipairs(themes.choices)do
    ui.theme=themes.get(theme[1]);studio.lib.settings.theme=theme[1]
    for _,size in ipairs({{640,480,360},{1280,720,580},{1920,1080,980}})do
        for i,sample in ipairs(samples)do for _,withAuthor in ipairs({false,true})do
            local updater=sample.phase and {phase=sample.phase,env={platform={}},
                candidate=sample.notes and {version='0.99.0',notes=sample.notes},
                job=sample.cancel and {mode='Prepare'},
                result=sample.message and {message=sample.message}}or nil
            seen={};pills={};notesChild=nil;sanitized=nil;notesWrapped=false
            guiIo.DisplaySize=im.ImVec2(size[1],size[2]);im.NewFrame()
            im.SetNextWindowPos(im.ImVec2(20,20),im.Cond.Always)
            im.SetNextWindowSize(im.ImVec2(size[3],size[2]-40),im.Cond.Always)
            im.Begin('Обновления##native-'..theme[1]..'-'..size[1]..'-'..i..tostring(withAuthor),nil,im.WindowFlags.NoSavedSettings)
            local x0=im.GetCursorScreenPos().x
            local available=im.GetContentRegionAvail().x
            local wide=available>=560
            updateUi.draw(studio,ui,updater,cb,withAuthor and publicAuthor or nil)
            check(#stack==0,'balanced UI scopes')
            check(#pills==2 and pills[1][1]=='PA '..core.VERSION and pills[2][1]==sample.text and pills[2][2]==sample.tone,'version and phase are in the first status strip')
            for _,id in ipairs(baseFields)do check(seen[id],'Missing ##'..id)end
            check((seen['updates-enabled'].x~=seen['updates-on-start'].x)==wide,'settings columns follow available width')
            check((seen['updates-repository'].x~=seen['updates-timeout'].x)==wide,'source and timeout adapt to available width')
            check((seen['updates-check']~=nil)==(sample.check==true))
            check((seen['updates-download']~=nil)==(sample.download==true))
            check((seen['updates-cancel']~=nil)==(sample.cancel==true))
            check((seen['updates-backups']~=nil)==(updater~=nil))
            check((seen['author-binds']~=nil)==withAuthor and (seen['author-settings']~=nil)==withAuthor)
            if withAuthor then check((seen['author-binds'].x~=seen['author-settings'].x)==(available>=420))end
            local primary=seen['updates-download']or seen['updates-check']or seen['updates-cancel']
            if primary then
                check(primary.x>=x0-1 and primary.y<seen['updates-enabled'].y,'primary action must be above settings')
                if withAuthor then check(primary.y<seen['author-binds'].y,'primary action must be above author presets')end
            end
            check(notesWrapped==(sample.notes==longNotes),'Only long release notes need a child window')
            if notesChild then check(primary.y<notesChild.y,'Long notes always follow the primary action')end
            if sample.notes and (not notesChild or notesChild.visible)then check(sanitized,'Notes must be rendered without control characters')end
            im.End();im.Render();frames=frames+1
        end end
    end
end
studio:release();im.DestroyContext(ctx)
local out=assert(io.open(tests..'UPDATER_NATIVE32_RESULTS.json','wb'))
out:write(string.format('{"status":"passed","checks":%d,"frames":%d,"themes":4,"resolutions":3,"native_unicode_io":true,"hidden_worker_handshake":true,"network_requests":0,"real_game_written":false,"gta_started":false}\n',checks,frames));out:close()
print('Updater native32: '..checks..' checks; hidden process/Unicode receipt and UI passed; no network or GTA.')
