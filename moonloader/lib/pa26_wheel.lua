-- Cached binding catalogue, geometry and hover state for the two-level wheel.
-- No game APIs, network or chat sends; drawing only uses the supplied ImGui context.
local core=require 'pa26_core'
local model=require 'pa26_bindings'
local binder=require 'pa26_binder'
local rpContext=require 'pa26_rp_context'
local M={HOVER_MS=110}
local tau=2*math.pi
local definitions={
    citizen={id='citizen',name='Гражданин'},documents={id='documents',name='Документы'},
    detention={id='detention',name='Задержание'},frisk={id='frisk',name='Досмотр'},
    wanted={id='wanted',name='Розыск и штрафы',label='Розыск\nи штрафы'},
    service={id='service',name='Служба'},leadership={id='leadership',name='Руководство'},custom={id='custom',name='Свои бинды'},
}
M.profiles={compact={'citizen','detention','wanted','service'},
    extended={'citizen','detention','wanted','service','leadership','custom'},
    seven={'citizen','detention','frisk','wanted','service','leadership','custom'},
    full={'citizen','documents','detention','frisk','wanted','service','leadership','custom'}}
M.systemRows={{'sos','SOS'},{'shots','Shots fired'},{'code0','CODE 0'},{'assist-megaphone','Мегафон'},
    {'assist-traffic-nearest','Начать 10-55 с ближайшим авто'},
    {'patrol-open','Патруль · открыть'},{'patrol-pause','Патруль · пауза'},{'patrol-resume','Патруль · продолжить'},
    {'patrol-finish','Патруль · завершить'},{'procedure-wanted','Помощник розыска'},{'procedure-wanted_list','Список преступников'},
    {'procedure-fine','Штраф'},{'procedure-mark','Пеленгация'},{'pa-fast-wanted','Быстрая выдача розыска УК/АК'}}
for _,r in ipairs({{'pa-bulletins','Ориентировки и угон'},{'pa-finish-stop','Завершить 10-55 · Code 4'},
 {'pa-call911','Принять последний вызов 9-1-1'},{'pa-share-coordinates','Координаты OOC'},
 {'pa-patrol-busy','Перерыв / доступность'},{'pa-copilot','Панель Copilot'},{'pa-vehicle-bulletins','Ориентировки по автомобилям'},
 {'pa-custody-timers','Таймеры задержания'}})do M.systemRows[#M.systemRows+1]=r end
M.copilotRows={{'stop_order','Остановить авто','service','car'},{'stop','Доклад 10-55','service','car'},
 {'pursuit','10-57 VICTOR','service','car'},{'high_risk','10-66','detention','car'},
 {'approach','Осмотр салона','documents','foot'},{'foot','10-57 FOXTROT','detention','foot'},
 {'documents','Проверка документов','documents','foot'},{'explain_stop','Причина остановки','documents','both'},
 {'explain_detention','Основание и права','detention','any'},{'rights','Адвокат и звонок','detention','foot'}}
for _,r in ipairs({{'tire','Предупреждение: колёса','citizen','car'},{'risk_order','10-66 · Ключи и выход','detention','car'},
 {'return_car','Вернуться в салон','detention','car'},{'lost','Потерян · CODE 4 ADAM','detention','car'},
 {'finish','Завершить ситуацию','detention','any'},{'fast_wanted','Розыск по авто 8.1 · без /pt','wanted','car'},
 {'call911','Вызов 9-1-1 · Код 3','service','car'},{'arrived','Прибыл на вызов','service','car'}})do M.copilotRows[#M.copilotRows+1]=r end
M.copilotRows[#M.copilotRows+1]={'fast_pt','Быстрый /pt рядом','wanted','any'}
M.copilotRows[#M.copilotRows+1]={'patrol_continue','Продолжаю патруль · Код 4','service','any'}
for _,r in ipairs(M.copilotRows)do M.systemRows[#M.systemRows+1]={'copilot-'..r[1],r[2]}end
M.systemRows[#M.systemRows+1]={'copilot-pursuit_mark','Розыск / метка погони'}
function M.context(s)
    if not s then return 'none'end
    if s.inVehicle==true then return 'car'end
    if s.inVehicle==false then return 'foot'end
    local phase=s.copilot and s.copilot.phase
    return phase=='Преследование'and'car'or(phase=='10-57 FOXTROT'or phase=='10-55'or phase=='10-66')and'foot'or'none'
end
function M.contextRevision(s)
    local c=s and s.copilot or{};local codes={none=0,car=1,foot=2}
    local pin=({fast_wanted=1,combat_wanted=2,pursuit_mark=3})[c.pinned or'']or 0
    return (codes[M.context(s)]or 0)*10+pin
end
local aliases={['гражданин']='citizen',['общение']='citizen',['документы']='documents',
    ['задержание']='detention',['наручники']='detention',['миранда']='detention',['арест']='detention',
    ['досмотр']='frisk',['обыск']='frisk',['проверки']='wanted',['розыск']='wanted',['штрафы']='wanted',['розыск и штрафы']='wanted',
    ['служба']='service',['патруль']='service',['связь']='service',['рация']='service',['sos']='service',
    ['руководство']='leadership',['кадры']='leadership',['свои бинды']='custom'}
function M.groupFor(binding,profile)
    local group=binding.wheel_group
    if not group or group=='auto' then group=aliases[model.casefold(binding.category):match('^%s*(.-)%s*$')] or 'custom' end
    if profile~='full'and group=='documents'then group='citizen' end
    if profile~='full'and profile~='seven'and group=='frisk'then group='detention' end
    if profile=='compact' and (group=='leadership' or group=='custom') then group='service' end
    return definitions[group] and group or 'service'
end
function M.categoryName(id,names)
    local name=type(names)=='table'and names[id]
    return type(name)=='string'and name:find('%S')and name or definitions[id]and definitions[id].name or 'Категория'
end
function M.categoryChoices(names)
    local out={{'auto','По категории бинда'}}
    for _,id in ipairs(M.profiles.full)do out[#out+1]={id,M.categoryName(id,names)}end
    return out
end
function M.systemCategoryChoices(names)
    local out={{'disabled','Отключено (не показывать в колесе)'},{'auto','По умолчанию'}}
    for _,id in ipairs(M.profiles.full)do out[#out+1]={id,M.categoryName(id,names)}end;return out
end
function M.systemGroup(lib,id,fallback)
    local groups=lib.settings.wheel_system_groups or{}
    local group=groups[id] or fallback
    if group=='disabled'then return group end
    return M.groupFor({wheel_group=group,category=''},lib.settings.wheel_profile or'compact')
end
function M.hasAuthorWantedList(lib)
    local bind=model.find(lib,3)
    return bind and bind.author_ref=='A03' and bind.enabled and bind.wheel_visible and
        ('\n'..bind.script..'\n'):find('\n/wanted\n',1,true)~=nil
end
function M.procedureItems(lib)
    local cfg=lib.procedures;local out={}
    if not cfg then return out end
    for _,kind in ipairs({'wanted','fine','mark'})do if require('pa26_case_forms').enabled(cfg,kind)then
        out[#out+1]={kind='procedure',id='procedure-'..kind,procedure=kind,category=M.systemGroup(lib,'procedure-'..kind,'wanted'),name=cfg[kind..'_label'],
            wheel_visible=cfg[kind..'_wheel'],quick=cfg[kind..'_quick'],needsTarget=false}
    end end
    if cfg.wanted_assistant_enabled and cfg.wanted_enabled then
        local fallback=M.hasAuthorWantedList(lib) and 'disabled' or 'wanted'
        out[#out+1]={kind='procedure',id='procedure-wanted_list',procedure='wanted_list',category=M.systemGroup(lib,'procedure-wanted_list',fallback),name='Список преступников',wheel_visible=cfg.wanted_wheel,quick=cfg.wanted_quick,needsTarget=false}
    end
    return out
end
M.activeScope=require('pa26_wheel_scope').active
function M.build(lib,revision,includeAlerts,serviceState)
    local scope=M.activeScope(lib,serviceState);lib=require('pa26_wheel_scope').project(lib,scope)
    if lib.settings.wheel_mode=='classic' then return nil end
    local profile=lib.settings.wheel_profile or 'compact'
    local ids=M.profiles[profile] or M.profiles.compact
    local out={scope=scope,profile=profile,revision=revision or 0,categories={},byId={},byCategory={},bySystem={}}
    for _,id in ipairs(ids) do
        local d=definitions[id];local custom=lib.settings.wheel_names and lib.settings.wheel_names[id]
        local name=M.categoryName(id,lib.settings.wheel_names)
        local cat={id=id,name=name,label=custom and custom:find('%S')and name or d.label or name,items={},child_limit=lib.settings.wheel_child_limit}
        out.categories[#out.categories+1]=cat; out.byCategory[id]=cat
    end
    local function place(item)
        item.category=M.systemGroup(lib,item.id,item.category)
        if item.category=='disabled'then return end
        out.bySystem[item.id]=item;out.byCategory[item.category].items[#out.byCategory[item.category].items+1]=item
    end
    if includeAlerts and lib.alerts and lib.alerts.enabled and lib.alerts.on_duty then
        for _,spec in ipairs({{'sos','SOS\nподдержка'},{'shots','Доклад о\nстрельбе'},{'code0','CODE 0\nранение'}}) do
            if lib.alerts[spec[1]..'_enabled']~=false then
            local item={kind='alert',id=spec[1],category='service',name=spec[2],needsTarget=false}
            if item.id=='code0' then
                item.disabled=not (serviceState and core.finite(serviceState.health) and serviceState.health>0 and serviceState.health<=lib.alerts.code0_health)
                item.reason='CODE 0: нужен живой офицер с HP ≤ '..lib.alerts.code0_health..'.'
            end
            place(item)
            end
        end
    end
    if includeAlerts and lib.vehicle and lib.vehicle.megaphone_wheel then
        local item={kind='assist',id='assist-megaphone',category='service',name='Мегафон',needsTarget=false}
        place(item)
    end
    if includeAlerts and lib.patrol_session and lib.patrol_session.enabled then
        local view=serviceState and serviceState.patrolSession or {};local a=view.active
        local rows={{'patrol-open',a and 'Патруль\nи экипаж'or 'Начать\nпатруль'}}
        if a then rows[#rows+1]={a.status=='paused'and 'patrol-resume'or 'patrol-pause',a.status=='paused'and 'Продолжить\nпатруль'or 'Пауза\nпатруля'};rows[#rows+1]={'patrol-finish','Завершить\nпатруль'}end
        for _,row in ipairs(rows)do
            local item={kind='patrol',id=row[1],category='service',name=row[2],needsTarget=false}
            place(item)
        end
    end
    if includeAlerts then for _,item in ipairs(M.procedureItems(lib))do if item.wheel_visible then
        place(item)
    end end end
    local stance={wheelScope=scope}
    for _,b in ipairs(lib.bindings) do if b.wheel_visible then
        local req=binder.requirements(rpContext.stanceBinding(b,stance))
        local item={id=b.id,name=b.name,binding=model.copy(b),needsTarget=req.target,category=M.groupFor(b,profile)}
        out.byId[b.id]=item; local cat=out.byCategory[item.category]
        cat.items[#cat.items+1]=item
        local placed={[item.category]=true}
        for _,g in ipairs(b.wheel_extra_groups or{})do
            local group=M.groupFor({wheel_group=g,category=''},profile)
            if out.byCategory[group]and not placed[group]then local extra=model.copy(item);extra.category=group;out.byCategory[group].items[#out.byCategory[group].items+1]=extra;placed[group]=true end
        end
    end end
    -- Operational actions have their own feature gate, independent of SOS.
    local cp=lib.vehicle and lib.vehicle.copilot
    if lib.vehicle and lib.vehicle.enabled and cp and cp.enabled and serviceState then
        place({kind='assist',id='assist-traffic-nearest',category='service',name='Начать 10-55\nс ближайшим авто',needsTarget=false,
            disabled=not serviceState.onDuty,reason='Включите «На службе» в настройках PA.'})
        local context=M.context(serviceState);local v=serviceState.copilot or{}
        for _,r in ipairs(M.copilotRows)do if r[4]==context or r[4]=='both'and context~='none'or r[4]=='any'then
            if (r[1]~='approach'and r[1]~='foot'or v.car)and(r[1]~='fast_wanted'or v.pinned=='fast_wanted')then
                place({kind='copilot',id='copilot-'..r[1],action=r[1],category=r[3],name=r[2],disabled=not serviceState.onDuty,reason='Включите «На службе» в настройках PA.',needsTarget=r[4]=='any'and context=='none'and r[1]~='fast_pt'and r[1]~='patrol_continue'})
            end
        end end
        if v.pinned and v.car then place({kind='copilot',id='copilot-pursuit_mark',action=v.pinned,category='wanted',name=v.pinned=='pursuit_mark'and'Только /pt'or'Розыск · без /pt',needsTarget=false})end
    end
    if includeAlerts then
        for _,r in ipairs({{'pa-bulletins','Ориентировки и угон','wanted'},
          {'pa-finish-stop','Завершить 10-55 · Code 4','citizen'},
          {'pa-call911','Принять последний вызов 9-1-1','service'},{'pa-share-coordinates','Координаты OOC','service'},
          {'pa-patrol-busy','Перерыв / доступность','leadership'},{'pa-copilot','Панель Copilot','leadership'},
          {'pa-vehicle-bulletins','Ориентировки по автомобилям','leadership'},{'pa-custody-timers','Таймеры задержания','leadership'}})do
            if lib.settings.wheel_system_groups and lib.settings.wheel_system_groups[r[1]]and lib.settings.wheel_system_groups[r[1]]~='disabled'then
                place({kind='assist',id=r[1],name=r[2],category=r[3],needsTarget=false})
            end
        end
    end
    local order=require 'pa26_wheel_order';local stored=lib.settings.wheel_order or{}
    order.sort(out.categories,stored.root,function(c)return c.id end)
    for _,cat in ipairs(out.categories)do order.sort(cat.items,stored[cat.id],order.key)end
    return out
end
function M.entries(cat)
    if #cat.items==0 then return {{kind='settings',category=cat.id,name='Добавить\nдействия'}} end
    local custom=core.finite(cat.child_limit)and cat.child_limit>0 and math.floor(cat.child_limit)or nil
    local out={}; local limit=custom and math.min(#cat.items,custom)or(#cat.items<=6 and #cat.items or 5)
    for i=1,limit do local e=cat.items[i]; out[i]={kind=e.kind or 'binding',id=e.id,category=cat.id,name=e.name} end
    if #cat.items>limit then out[#out+1]={kind='more',category=cat.id,name='Ещё '..(#cat.items-limit)..'\nи поиск'} end
    return out
end
function M.available(catalog,route,demo,target)
    if not route then return false end
    local cat=catalog.byCategory[route.category]
    if route.kind=='more' then local entries=cat and M.entries(cat);return entries~=nil and entries[#entries].kind=='more'end
    if route.kind=='settings' then return cat~=nil and #cat.items==0 end
    if route.kind=='alert'or route.kind=='patrol'or route.kind=='procedure'or route.kind=='assist'or route.kind=='copilot'then
        local item=catalog.bySystem and catalog.bySystem[route.id]
        if type(item)~='table'or item.kind~=route.kind or item.category~=route.category then return false,'Действие недоступно.' end
        return not item.disabled,item.disabled and item.reason or nil
    end
    local item=route.kind=='binding' and catalog.byId[route.id]
    if item and item.category~=route.category and cat then for _,candidate in ipairs(cat.items)do if candidate.id==route.id then item=candidate;break end end end
    if not item or item.category~=route.category then return false,'Действие недоступно.' end
    if not item.binding.enabled then return false,'Бинд выключен.' end
    if item.needsTarget and not demo and not target then return false,'Выберите человека для этого действия.' end
    return true
end
function M.sameRoute(a,b)
    return type(a)=='table' and type(b)=='table' and a.kind==b.kind and a.id==b.id and a.category==b.category
end
function M.layout(width,height,count)
    if not core.finite(width) or not core.finite(height) or not M.profiles.compact or
        (count~=4 and count~=6 and count~=7 and count~=8) then return nil end
    local scale=math.min(1,(width-32)/740,(height-32)/760)
    if scale<.55 then return nil end
    local w,h=740*scale,760*scale
    local x,y=(width-w)/2,(height-h)/2
    return {scale=scale,width=w,height=h,left=x,top=y,cx=x+370*scale,cy=y+355*scale,
        inner=82*scale,rootOuter=176*scale,childInner=188*scale,outer=306*scale,count=count,step=tau/count}
end
local function angle(dx,dy) return math.atan2(dy,dx) end
local function relative(a,center) return (a-center+math.pi)%tau-math.pi end
function M.rootAt(layout,dx,dy)
    local r=math.sqrt(dx*dx+dy*dy)
    if r<layout.inner or r>layout.rootOuter then return nil end
    local offset=(angle(dx,dy)+math.pi/2)%tau
    local within=offset%layout.step
    if within<.014 or within>layout.step-.014 then return nil end
    return math.floor(offset/layout.step)+1
end
function M.arc(layout,index,count)
    local center=-math.pi/2+(index-.5)*layout.step
    local span=math.min(288,math.max(48,count*24))*math.pi/180
    return {center=center,first=center-span/2,last=center+span/2,span=span,step=span/count}
end
function M.hover(nav,catalog,layout,dx,dy,now,blocked,demo,target)
    nav.choice=nil; nav.reason=nil
    if blocked or not core.finite(dx) or not core.finite(dy) or not core.finite(now) then nav.candidate=nil; return nil end
    local r=math.sqrt(dx*dx+dy*dy)
    if r<layout.inner then nav.active=nil; nav.candidate=nil; return nil end
    if r>layout.outer then nav.candidate=nil; return nil end
    local root=M.rootAt(layout,dx,dy)
    if root then
        if nav.active and root~=nav.active then
            local center=-math.pi/2+(nav.active-.5)*layout.step
            if math.abs(relative(angle(dx,dy),center))<layout.step/2+.055 then root=nav.active end
        end
        if root==nav.active then nav.candidate=nil
        elseif root~=nav.candidate then nav.candidate=root; nav.since=now
        else local elapsed=core.elapsed(now,nav.since)
            if not elapsed then nav.since=now
            elseif elapsed>=M.HOVER_MS then nav.active=root; nav.candidate=nil end
        end
        return nil -- Root categories never commit a binding.
    end
    nav.candidate=nil -- Opening a category requires continuous hover inside its visible sector.
    if r<layout.childInner or not nav.active then return nil end -- Stable bridge between rings.
    local cat=catalog.categories[nav.active]; if not cat then return nil end
    local entries=M.entries(cat); local arc=M.arc(layout,nav.active,#entries)
    local d=relative(angle(dx,dy),arc.center)
    if d< -arc.span/2 or d>=arc.span/2 then return nil end
    local pos=(d+arc.span/2)/arc.step
    if math.min(pos%1,1-pos%1)<.045 then return nil end -- Quiet angular gaps.
    local entry=entries[math.floor(pos)+1]
    local enabled,reason=M.available(catalog,entry,demo,target)
    nav.reason=reason
    if enabled then nav.choice=model.copy(entry) end
    return nav.choice
end
local function cornersFit(x,y,w,h,inner,outer,middle,span)
    for _,dx in ipairs({-w/2,w/2}) do for _,dy in ipairs({-h/2,h/2}) do
        local px,py=x+dx,y+dy; local r=math.sqrt(px*px+py*py)
        if r<inner+5 or r>outer-5 or math.abs(relative(angle(px,py),middle))>span/2-.024 then return false end
    end end
    return true
end
-- Fit native text to its actual wedge. Long action names also appear below the wheel.
local labelCache,labelCacheCount={},0
function M.fitLabel(font,text,size,wrap,inner,outer,middle,span,offset)
    local key=table.concat({tostring(font),text,size,wrap,inner,outer,middle,span,offset or 0},'|')
    local cached=labelCache[key]
    if cached==false then return nil end
    if cached then return cached.size,cached.extent,cached.text,cached.wrap end
    local r=(inner+outer)/2; local x,y=math.cos(middle)*r,math.sin(middle)*r+(offset or 0)
    local originalSize=size
    while #text>0 do
        for candidate=originalSize,11,-1 do
            local wordWidth=0
            for word in text:gmatch('%S+') do wordWidth=math.max(wordWidth,font:CalcTextSizeA(candidate,100000,0,word).x) end
            for candidateWrap=wrap,math.max(36,wrap-60),-20 do
            if candidateWrap>=wordWidth then
            local extent=font:CalcTextSizeA(candidate,100000,candidateWrap,text)
            if cornersFit(x,y,extent.x,extent.y,inner,outer,middle,span) then
                cached={size=candidate,extent={x=extent.x,y=extent.y},text=text,wrap=candidateWrap}
                if labelCacheCount>=256 then labelCache={};labelCacheCount=0 end
                labelCache[key]=cached;labelCacheCount=labelCacheCount+1
                return candidate,cached.extent,text,candidateWrap
            end
            end
        end end
        if offset then
            -- Keep the whole name when sharing the wedge with an icon.
            if labelCacheCount>=256 then labelCache={};labelCacheCount=0 end
            labelCache[key]=false;labelCacheCount=labelCacheCount+1
            return nil
        end
        local chars={};for c in text:gmatch('[%z\1-\127\194-\244][\128-\191]*') do if c~='…' then chars[#chars+1]=c end end
        if #chars<=1 then break end
        text=table.concat(chars,'',1,math.max(1,#chars-4))..'…'
    end
    return 11,{x=0,y=0},'',wrap
end
function M.shortLabel(text)
    local chars={}; for c in text:gmatch('[%z\1-\127\194-\244][\128-\191]*') do chars[#chars+1]=c end
    if #chars<=42 then return text end
    local short=table.concat(chars,'',1,39):gsub('%s+%S*$','')
    return short..'…'
end
function M.editHit(catalog,layout,nav,dx,dy)
 local root=M.rootAt(layout,dx,dy)
 if root then local c=catalog.categories[root];return{ring='root',category='root',index=root,key=c.id,name=c.name}end
 local radius=math.sqrt(dx*dx+dy*dy)
 if radius<layout.childInner or radius>layout.outer or not nav.active then return end
 local c=catalog.categories[nav.active];if not c then return end
 local entries=M.entries(c);local arc=M.arc(layout,nav.active,#entries);local delta=relative(angle(dx,dy),arc.center)
 if delta< -arc.span/2 or delta>=arc.span/2 then return end
 local pos=(delta+arc.span/2)/arc.step;if math.min(pos%1,1-pos%1)<.045 then return end
 local i=math.floor(pos)+1;local e=entries[i]
 if not e or not e.id then return end
 return{ring='child',category=c.id,index=i,key=require('pa26_wheel_order').key(e),name=e.name}
end
function M.edgeArc(list,vec,cx,cy,r,a,b,color,width)
 local segments=math.max(5,math.ceil((b-a)*22))
 for i=0,segments-1 do
  local x=a+(b-a)*i/segments;local y=a+(b-a)*(i+1)/segments
  list:AddLine(vec(cx+math.cos(x)*r,cy+math.sin(x)*r),vec(cx+math.cos(y)*r,cy+math.sin(y)*r),color,width)
 end
end
function M.outline(list,vec,cx,cy,inner,outer,a,b,color,width)
 for _,r in ipairs({inner+3,outer-3})do M.edgeArc(list,vec,cx,cy,r,a,b,color,width)end
 for _,v in ipairs({a,b})do list:AddLine(vec(cx+math.cos(v)*inner,cy+math.sin(v)*inner),vec(cx+math.cos(v)*outer,cy+math.sin(v)*outer),color,width)end
end
function M.draw(im,layout,catalog,nav,info,fonts)
    local list,vec=im.GetWindowDrawList(),im.ImVec2
    local scale=layout.scale
    local themes=require 'pa26_theme';local p=themes.get(info.theme)
    local icons=require 'pa26_icons'
    local function color(r,g,b,a) return im.ColorConvertFloat4ToU32(im.ImVec4(r,g,b,a)) end
    local white,muted=themes.u32(im,p.text),themes.u32(im,p.textMuted)
    local accent,divider=themes.u32(im,p.wheelAccent),themes.u32(im,p.wheelDivider)
    local function centered(text,font,size,x,y,wrap,tint)
        font=font or im.GetFont(); size=size*scale; wrap=(wrap or 680)*scale
        local extent=font:CalcTextSizeA(size,100000,wrap,text)
        list:AddTextFontPtr(font,size,vec(x-extent.x/2,y-extent.y/2),tint or white,text,nil,wrap)
    end
    local function sector(inner,outer,first,last,fill)
        local gap=.014; first=first+gap; last=last-gap
        local segments=math.max(5,math.ceil((last-first)*22))
        for i=0,segments-1 do
            local a=first+(last-first)*i/segments; local b=first+(last-first)*(i+1)/segments
            list:PathClear()
            list:PathLineTo(vec(layout.cx+math.cos(a)*inner,layout.cy+math.sin(a)*inner))
            list:PathLineTo(vec(layout.cx+math.cos(a)*outer,layout.cy+math.sin(a)*outer))
            list:PathLineTo(vec(layout.cx+math.cos(b)*outer,layout.cy+math.sin(b)*outer))
            list:PathLineTo(vec(layout.cx+math.cos(b)*inner,layout.cy+math.sin(b)*inner))
            list:PathFillConvex(fill)
        end
        for _,a in ipairs({first,last})do
            list:AddLine(vec(layout.cx+math.cos(a)*inner,layout.cy+math.sin(a)*inner),
                vec(layout.cx+math.cos(a)*outer,layout.cy+math.sin(a)*outer),divider,math.max(1,scale))
        end
    end
    local body=fonts.button or im.GetFont()
    for i,cat in ipairs(catalog.categories) do
        local first=-math.pi/2+(i-1)*layout.step; local last=first+layout.step
        local active=nav.active==i; local pending=nav.candidate==i
        sector(layout.inner,layout.rootOuter,first,last,themes.u32(im,active and p.wheelRootActive or pending and p.wheelRootPending or p.wheelRoot))
        if active then M.edgeArc(list,vec,layout.cx,layout.cy,layout.rootOuter-1.6*scale,first+.023,last-.023,accent,2.5*scale)end
        for n,e in ipairs({nav.editSource or false,nav.editTarget or false})do if e and e.ring=='root'and e.key==cat.id then
            M.outline(list,vec,layout.cx,layout.cy,layout.inner,layout.rootOuter,first,last,n==1 and color(.25,1,.65,1)or color(1,.8,.25,1),3*scale)
        end end
        local middle=(first+last)/2
        local x,y=math.cos(middle)*129,math.sin(middle)*129
        local maxWrap=layout.count==4 and 118 or layout.count==6 and 96 or layout.count==7 and 84 or 76
        local name=catalog.scope=='car'and cat.id=='frisk'and'handcuffs'or icons.wheel[cat.id]
        local size,extent,text,wrap,offset
        if info.icons~=false and scale>=.72 and icons.owner==im and icons.get(name) and
            cornersFit(x,y-12,18,18,82,176,middle,layout.step)then
            size,extent,text,wrap=M.fitLabel(body,cat.label,17,maxWrap,82,176,middle,layout.step,11)
            if size and icons.draw(im,name,layout.cx+(x-9)*scale,layout.cy+(y-21)*scale,18*scale,nil,1,list,p.wheelAccent)then
                offset=11
            end
        end
        if not offset then size,extent,text,wrap=M.fitLabel(body,cat.label,18,maxWrap,82,176,middle,layout.step)end
        list:AddTextFontPtr(body,size*scale,vec(layout.cx+(x-extent.x/2)*scale,
            layout.cy+(y+(offset or 0)-extent.y/2)*scale),white,text,nil,wrap*scale)
    end
    local active=nav.active and catalog.categories[nav.active]
    if active then
        local entries=M.entries(active); local arc=M.arc(layout,nav.active,#entries)
        for i,entry in ipairs(entries) do
            local first=arc.first+(i-1)*arc.step; local last=first+arc.step; local middle=(first+last)/2
            local available=M.available(catalog,entry,info.demo,info.target)
            local selected=M.sameRoute(nav.choice,entry)
            sector(layout.childInner,layout.outer,first,last,themes.u32(im,selected and p.wheelChildSelected or
                available and p.wheelChild or p.wheelChildDisabled))
            if selected then M.edgeArc(list,vec,layout.cx,layout.cy,layout.outer-1.6*scale,first+.023,last-.023,accent,2.5*scale)end
            local label=M.shortLabel(entry.name)
            local size,extent,text,wrap=M.fitLabel(body,label,17,120,188,306,middle,arc.step)
            local radius=(layout.childInner+layout.outer)/2
            list:AddTextFontPtr(body,size*scale,vec(layout.cx+math.cos(middle)*radius-extent.x*scale/2,
                layout.cy+math.sin(middle)*radius-extent.y*scale/2),available and white or muted,text,nil,wrap*scale)
        end
    end
    for n,e in ipairs({nav.editSource or false,nav.editTarget or false})do
        if e and e.ring=='child'and active and e.category==active.id then
            local entries=M.entries(active);local arc=M.arc(layout,nav.active,#entries)
            M.outline(list,vec,layout.cx,layout.cy,layout.childInner,layout.outer,arc.first+(e.index-1)*arc.step,arc.first+e.index*arc.step,
                n==1 and color(.25,1,.65,1)or color(1,.8,.25,1),3*scale)
        end
    end
    list:AddCircleFilled(vec(layout.cx,layout.cy),layout.inner-3*scale,themes.u32(im,p.wheelCenter),80)
    list:AddCircle(vec(layout.cx,layout.cy),layout.inner-3*scale,themes.u32(im,p.wheelAccent,.70),80,1.6*scale)
    centered('Police Assistant · '..(catalog.scope=='car'and'В МАШИНЕ'or'ПЕШКОМ'),fonts.heading,20,layout.cx,layout.top+24*scale,600)
    centered(info.demo and 'ID 42' or info.target and ('ID '..info.target.id) or 'Нет цели',fonts.id,26,layout.cx,layout.cy-17*scale,146)
    centered(info.demo and 'Демо-игрок' or info.nickname or 'Свои действия',fonts.body,14,layout.cx,layout.cy+20*scale,138,muted)
    local status=nav.reason or nav.choice and (nav.choice.kind=='binding' and catalog.byId[nav.choice.id].name or nav.choice.name) or
        active and (active.name..' · '..#active.items..' действий') or 'Наведите на категорию'
    if nav.editSource then status='Перемещение: «'..M.shortLabel(nav.editSource.name:gsub('\n',' '))..'» → отпустите ЛКМ'end
    centered(status,fonts.body,16,layout.cx,layout.top+676*scale,650)
    if info.editEnabled then centered('Ctrl + ЛКМ по сектору — перетащить и поменять местами',fonts.small,12,layout.cx,layout.top+703*scale,700,muted)end
    centered('К центру — назад · '..info.key..' отпустить или кликнуть — выбрать · Esc — отмена',fonts.small,14,
        layout.cx,layout.top+723*scale,700,muted)
end
return M
