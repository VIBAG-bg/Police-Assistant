local model=require 'pa26_bindings'
local core=require 'pa26_core'
local menu=require 'pa26_menu'
local groups=require 'pa26_ui_groups'
local themes=require 'pa26_theme'
local updaterModel=require 'pa26_updater'
local M={}

local status={
    idle={'Готов к проверке','muted'},
    checking={'Проверка GitHub…','warn'},
    available={'Новая версия найдена','safe'},
    current={'Актуальная версия','safe'},
    downloading={'Скачивание и проверка…','warn'},
    waiting={'Готово · закройте GTA для установки','warn'},
    installed={'Обновление установлено','safe'},
    rolled_back={'Предыдущая версия восстановлена','warn'},
    cancelled={'Обновление отменено','muted'},
    error={'Обновление остановлено','alert'},
    unavailable={'Помощник обновления недоступен.','alert'},
}
local safetyHelp='Загрузка начинается по вашей кнопке. Установка ждёт полного выхода из GTA. Личные JSON/INI, бинды, заметки и журналы сохраняются. Перед установкой их актуальные копии и прежние файлы PA сохраняются отдельно. Резервные копии хранятся до ручного удаления.'
local authorHelp='Официальные наборы загружаются с того же GitHub. Перед применением PA показывает изменения и спрашивает ДА / НЕТ. Профиль, контакты, заметки и журналы сохраняются. PA проверяет резервную копию перед заменой и перезапускает только помощник после применения.'
local sourceHelp='Официальный источник — VIBAG-bg/Police-Assistant. PA берёт публичные выпуски GitHub Releases и пакет pa26-update.zip. Пустое поле отключает запросы к GitHub. Вводите только владельца и репозиторий. Пароли и токены сюда не вводятся.'
local progressHelp='Отдельное окно на русском показывает зелёный прогресс после выхода из GTA. Его можно свернуть. До результата закрытие отключено. Возвращайтесь в игру после сообщения «Готово — можно запускать GTA». При раннем запуске помощник ждёт закрытия GTA и продолжает установку.'
local toggles={
    {'enabled','Включить проверку и загрузку обновлений##updates-enabled'},
    {'check_on_start','Проверять новую версию при входе##updates-on-start'},
    {'include_prerelease','Предлагать также предварительные выпуски##updates-prerelease'},
    {'show_progress_window','Показывать отдельное окно установки##updates-progress-window',progressHelp},
}

local function mutedLine(s,ui,text)
    if not text or text==''then return end
    local im=s.imgui
    local font,size=im.GetFont(),im.GetFontSize()
    local width=im.GetContentRegionAvail().x
    local layout=menu.labelLayout(font,size,width,text)
    local line=text
    if #layout.lines>1 then
        local tail=font:CalcTextSizeA(size,100000,0,'…').x
        line=menu.labelLayout(font,size,width-tail,text).lines[1].text..'…'
    end
    im.PushStyleColor(im.Col.Text,themes.vec(im,(ui.theme or themes.get(s.lib.settings.theme)).textMuted))
    ui.push(function()im.PopStyleColor(1)end)
    ui.text(line)
    ui.finish()
    if line~=text then s:tooltip(ui,text)end
end

local function drawNotes(s,ui,candidate)
    local im=s.imgui
    im.Separator()
    ui.text('Новая версия: '..candidate.version)
    local raw=candidate.notes
    if s.updatesNotesSource~=raw then
        s.updatesNotesSource=raw
        s.updatesNotes=type(raw)=='string'and core.validUtf8(raw)and
            raw:gsub('\r\n','\n'):gsub('\r','\n'):gsub('[%z\1-\8\11\12\14-\31\127]',' ')or ''
    end
    local notes=s.updatesNotes or ''
    if not notes:match('%S')then return end
    local height=132
    local width=im.GetContentRegionAvail().x
    local measured=im.GetFont():CalcTextSizeA(im.GetFontSize(),100000,math.max(1,width-24),notes).y
    if measured<=height then ui.text(notes);return end
    local visible=im.BeginChild('##updates-release-notes',im.ImVec2(0,height),true)
    ui.push(function()im.EndChild()end)
    if visible then ui.text(notes)end
    ui.finish()
end

local function option(s,ui,cfg,spec)
    local im=s.imgui
    local key,label,help=spec[1],spec[2],spec[3]
    local caption=label:match('^(.-)##')
    local style=im.GetStyle and im.GetStyle()
    local pad=style and style.FramePadding.y or 3
    local offset=im.GetFontSize()+pad*2+(style and style.ItemInnerSpacing.x or 4)
    local width=math.max(1,im.GetContentRegionAvail().x-offset-(help and 36 or 0))
    local fullWidth=im.GetFont():CalcTextSizeA(im.GetFontSize(),100000,0,caption).x
    if fullWidth<=width then
        cfg[key]=s:check(label,cfg[key])
    else
        local at=im.GetCursorScreenPos()
        -- Keep the complete native label and its ID. Draw a wrapped caption
        -- in the same column when the native one-line label would overflow.
        im.PushStyleColor(im.Col.Text,im.ImVec4(0,0,0,0));ui.push(function()im.PopStyleColor(1)end)
        cfg[key]=s:check(label,cfg[key])
        ui.finish()
        im.SetCursorScreenPos(im.ImVec2(at.x+offset,at.y+pad))
        im.PushTextWrapPos(im.GetCursorPosX()+width);ui.push(function()im.PopTextWrapPos()end)
        im.TextUnformatted(caption)
        ui.finish()
    end
    if help then im.SameLine(0,8);s:infoHint(ui,'updates-progress-help',help)end
end

local function drawSettings(s,ui,updater,run)
    local im=s.imgui
    local job=s.autosaves and s.autosaves.updates
    local cfg=model.copy(job and job.value or s.lib.settings.updates)
    local two=im.GetContentRegionAvail().x>=560
    if two then im.Columns(2,'##updates-toggles',false);ui.push(function()im.Columns(1)end)end
    for _,spec in ipairs(toggles)do
        option(s,ui,cfg,spec)
        if two then im.NextColumn()end
    end
    if two then ui.finish()end
    im.Separator()
    if two then im.Columns(2,'##updates-source',false);ui.push(function()im.Columns(1)end)end
    cfg.repository=s:field('GitHub: владелец/репозиторий##updates-repository','updates:repository',cfg.repository,256)
    if two then
        im.NextColumn()
        im.Dummy(im.ImVec2(0,im.GetFontSize()))
    end
    local timeout='Ожидание сети, с'
    local labelWidth=im.GetFont():CalcTextSizeA(im.GetFontSize(),100000,0,timeout).x
    im.PushItemWidth(math.max(40,im.GetContentRegionAvail().x-labelWidth-12));ui.push(function()im.PopItemWidth()end)
    local n=im.new.int(cfg.timeout_seconds)
    if im.SliderInt(timeout..'##updates-timeout',n,1,120)then cfg.timeout_seconds=n[0]end
    ui.finish()
    if two then ui.finish()end
    s:autoSettings('updates',{'settings','updates'},cfg)
    s:autosaveHint(ui,'updates')
    local platform=updater and updater.env and updater.env.platform
    if platform and s:button('Открыть резервные копии и отчёты##updates-backups',ui,nil,'secondary')then
        run(function()
            local ok=pcall(platform.openBackups,platform)
            if not ok then s:notify('Не удалось открыть папку обновлений.','updates',false)end
        end)
    end
end

local checkButton={'check','Проверить обновления##updates-check'}
local downloadButton={'download','Скачать и установить после выхода##updates-download',nil,'primary'}
local checkPrimary={{'check',checkButton[2],nil,'primary'}}
local candidateButtons={downloadButton,checkButton}
local authorButtons={{'binds','Обновить бинд-лист с GitHub##author-binds'},
    {'settings','Обновить настройки с GitHub##author-settings'}}

function M.draw(s,ui,updater,callbacks,author)
    local im=s.imgui;s.currentUi=ui;s.preferenceContext=true
    local function run(action)
        local ok,err
        if callbacks.afterUi then ok,err=callbacks.afterUi(action)end
        if not ok then s:notify(err or 'Помощник обновления недоступен.','updates',false)end
    end
    s:sectionCard(ui,'Обновления Police Assistant',function()
        local phase=updater and updater.phase or 'unavailable'
        local line=status[phase]or status.idle
        local candidate=updater and updater.candidate
        local text=phase=='available'and candidate and ('Доступна PA '..candidate.version)or line[1]
        local inline=im.GetContentRegionAvail().x>=360
        menu.statusPill(im,ui,'PA '..core.VERSION,'muted')
        if inline then im.SameLine(0,8)end
        menu.statusPill(im,ui,text,line[2])
        if updater and updater.result and updater.result.message then mutedLine(s,ui,updaterModel.message(updater.result.message))end
        if not updater then return end
        if not updater.job then
            groups.buttons(s,ui,candidate and candidateButtons or checkPrimary,function(action)
                run(function()
                    s:flushAutosave(callbacks,true)
                    if not(s.autosaves and s.autosaves.updates)then updater[action](updater)end
                end)
            end,true)
            if candidate then drawNotes(s,ui,candidate)end
        elseif updater.job.mode=='Prepare'and
            s:button('Отменить отложенное обновление##updates-cancel',ui,nil,'danger')then
            run(function()updater:cancel()end)
        end
    end,safetyHelp,'updates-safety')
    if author then
        s:sectionCard(ui,'Авторские бинды и настройки',function()
            ui.text('Отдельное обновление официальных биндов и настроек с подтверждением ДА / НЕТ.')
            groups.buttons(s,ui,authorButtons,function(kind)run(function()author:start(kind)end)end,true)
            mutedLine(s,ui,author.status)
        end,authorHelp,'updates-author-help')
    end
    s:sectionCard(ui,'Настройки обновлений и резервные копии',
        function()drawSettings(s,ui,updater,run)end,sourceHelp,'updates-source-help')
end
return M
