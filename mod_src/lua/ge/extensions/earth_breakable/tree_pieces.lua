-- Native-textured jagged splintered stumps, fresh-split pale wood splinters,
-- and detached canopy branches. The falling tree itself uses BeamNG's exact
-- native stock tree mesh in 6-DOF (zero procedural tree replacement!).
local M={}

local _vPos,_vRot,_vScale,_vRayP,_vRayD

local function ensureScratch()
  if not _vPos and vec3 then
    _vPos=vec3(0,0,0)
    _vRot=vec3(0,0,0)
    _vScale=vec3(1,1,1)
    _vRayP=vec3(0,0,0)
    _vRayD=vec3(0,0,-1)
  end
end

local function releaseSlot(e)
  if e then
    e.busy=false
    e.owner=nil
    e.obj:setHidden(true)
  end
end

local PROFILES={
  oak={key='oak',stump='stump_oak',branch='branch_oak',rRatio=.021,crownStart=.38,crownEnd=.92},
  birch={key='birch',stump='stump_birch',branch='branch_birch',rRatio=.016,crownStart=.35,crownEnd=.94},
  fir={key='fir',stump='stump_fir',branch='branch_fir',rRatio=.018,crownStart=.22,crownEnd=.95},
  palm={key='palm',stump='stump_palm',branch='branch_palm',rRatio=.015,crownStart=.80,crownEnd=.98},
  tropical={key='tropical',stump='stump_tropical',branch='branch_tropical',rRatio=.023,crownStart=.46,crownEnd=.94},
  eucalyptus={key='eucalyptus',stump='stump_birch',branch='branch_eucalyptus',rRatio=.016,crownStart=.36,crownEnd=.94},
  juniper={key='juniper',stump='stump_juniper',branch='branch_juniper',rRatio=.020,crownStart=.24,crownEnd=.92},
  bush={key='bush',stump=nil,branch='branch_tropical',rRatio=.012,crownStart=.15,crownEnd=.88,bush=true},
  bush_juniper={key='bush',stump=nil,branch='branch_juniper',rRatio=.012,crownStart=.15,crownEnd=.88,bush=true},
  dead={key='dead',stump='stump_oak',branch='branch_dead',rRatio=.020,crownStart=.35,crownEnd=.88,dead=true}
}

function M.profile(shape,group)
  local s=tostring(shape or ''):lower()
  local g=tostring(group or ''):lower()
  if s:find('_dead',1,true) or s:find('_bare',1,true) or s:find('snag',1,true) then
    return PROFILES.dead
  end
  if s:find('_bush',1,true) or s:find('bush_',1,true) or s:find('generibush',1,true) then
    return s:find('juniper',1,true) and PROFILES.bush_juniper or PROFILES.bush
  end
  if s:find('palm',1,true) or g=='palm' then return PROFILES.palm end
  if s:find('aspen',1,true) or s:find('birch',1,true) or g=='birch' then return PROFILES.birch end
  if s:find('eucalyptus',1,true) or s:find('poplar',1,true) or g=='eucalyptus' or g=='poplar' then
    return PROFILES.eucalyptus
  end
  if s:find('juniper',1,true) or s:find('olive',1,true) or s:find('cypress',1,true)
     or g=='juniper' or g=='olive' or g=='cypress' then
    return PROFILES.juniper
  end
  if s:find('pine',1,true) or s:find('fir',1,true) or s:find('redwood',1,true)
     or g=='conifer' or g=='pine_west' or g=='pine' or g=='fir' or g=='redwood' then
    return PROFILES.fir
  end
  if s:find('tro_',1,true) or s:find('tropical',1,true) or g=='tropical' then
    return PROFILES.tropical
  end
  return PROFILES.oak
end

local function make(b,key)
  local m=createObject('TSStatic')
  m.canSave=false
  m.hidden=true
  m.useInstanceRenderData=false
  m:setField('shapeName',0,'/lua/ge/extensions/earth_breakable/debris/'..key..'.dae')
  m:setField('collisionType',0,'None')
  m:setField('decalType',0,'None')
  m:setField('dynamic',0,'1')
  local tag=Sim.getUniqueName('EBTwig')
  m:registerObject(tag)
  if not scenetree.findObject(tag) then error('Failed to register '..key) end
  if scenetree.MissionGroup then
    pcall(function() scenetree.MissionGroup:addObject(m) end)
  end
  local e={obj=m,key=key,busy=false}
  b.pool[#b.pool+1]=e
  local list=b.byKey[key]
  if not list then list={};b.byKey[key]=list end
  list[#list+1]=e
  b.loaded[key]=true
  return e
end

local function acquire(b,key,allowCreate)
  local list=b.byKey[key]
  if list then
    for i=1,#list do
      local e=list[i]
      if not e.busy then e.busy=true;return e end
    end
  end
  if allowCreate and b.loaded[key] and #b.pool<128 and b.created<4 then
    local e=make(b,key)
    e.busy=true
    b.created=b.created+1
    return e
  end
end

local function acquireStump(b,key)
  local e=acquire(b,key,false)
  if e then return e end
  local list=b.byKey[key]
  if not list then return nil end
  local best,bestAge
  for i=1,#list do
    local cand=list[i]
    local ow=cand.owner
    if ow then
      local age=ow.splitSeq or 0
      if not bestAge or age<bestAge then best=ow;bestAge=age end
    end
  end
  if best then
    M.release(best)
    return acquire(b,key,false)
  end
  return nil
end

local order={
  -- Phase 1: Core splinter + stump + branch + roadside prop kit (pre-warmed early for zero impact lag!)
  'splinter_shard','splinter_chips','stump_oak','branch_oak',
  'water_geyser','water_spray','water_spray','water_spray','water_spray','water_spray','water_spray',
  'metal_debris','metal_debris','metal_debris','metal_debris',
  'glass_shard','glass_shard','glass_shard','glass_shard',
  'wood_plank','wood_plank','wood_plank','wood_plank',
  'water_geyser',
  'splinter_shard','splinter_chips','splinter_shard','splinter_chips',
  'branch_oak','branch_oak','branch_oak',
  'stump_palm','branch_palm','branch_palm','branch_palm',
  'stump_fir','branch_fir','branch_fir','branch_fir',
  'stump_tropical','branch_tropical','branch_tropical','branch_tropical',
  'splinter_shard','splinter_chips','splinter_shard','splinter_chips',
  -- Phase 2: Regional species
  'stump_birch','branch_birch','branch_birch','branch_birch',
  'branch_eucalyptus','branch_eucalyptus',
  'stump_juniper','branch_juniper','branch_juniper',
  'branch_dead','branch_dead','branch_dead',
  -- Phase 3: Extra pool depth for dense groves
  'splinter_shard','splinter_chips','splinter_shard','splinter_chips',
  'splinter_shard','splinter_chips','splinter_shard','splinter_chips',
  'stump_oak','stump_oak','stump_oak','stump_oak',
  'stump_palm','stump_palm','stump_fir','stump_fir',
  'stump_tropical','stump_tropical','stump_birch','stump_juniper',
  'branch_oak','branch_oak','branch_oak',
  'branch_palm','branch_palm','branch_fir','branch_fir',
  'branch_tropical','branch_tropical','branch_birch','branch_birch',
  'branch_eucalyptus','branch_juniper','branch_dead'
}

function M.init()
  return {
    pool={},byKey={},active={},geysers={},loaded={},
    count=0,emitted=0,cursor=1,created=0,next=0,seq=0,
    commonReady=false
  }
end

local libraries={
  {'trunk_chopped','wood_splinters','east_coast_usa','trees/common',true},
  {'eb_water_spray','eb_metal_dark',nil,'/art/shapes/earth_breakable/main.materials.json',false},
  {'ind_metal_plates','ind_glass_transparent',nil,'/art/shapes/objects/main.materials.json',false},
  {'Oak_bark_01','oak_leaves_01','east_coast_usa','trees/trees_oak',true},
  {'m_palm_trunk','m_fanpalm_leaves','west_coast_usa','trees/trees_palm',true},
  {'fir_bark','fir_leaves','east_coast_usa','trees/trees_douglasfir',true},
  {'tro_tree_1_trunk','tro_tree_1_leaves','jungle_rock_island','trees/trees_tropical_1',true},
  {'Birch_Bark_01','Birch_Leaves_01','east_coast_usa','trees/trees_aspen',false},
  {'m_eucalyptus_bark','m_eucalyptus_foliage','west_coast_usa','trees/trees_eucalyptus',false},
  {'juniper_bark','juniper_leave_01','Utah','trees/Juniper',false}
}

function M.prime(b,speed)
  if b.primeFailed or speed>2.5 or not loadJsonMaterialsFile or not Sim then return false end
  local idx=b.library or 1
  local lib=libraries[idx]
  if not lib then return true end
  local function present() return scenetree.findObject(lib[1]) and scenetree.findObject(lib[2]) end
  if not present() then
    local path=lib[3] and ('/levels/'..lib[3]..'/art/shapes/'..lib[4]..'/main.materials.json') or lib[4]
    if FS:fileExists(path) then pcall(loadJsonMaterialsFile,path) end
    if not present() and lib[5] then
      b.primeFailed=true
      return false
    end
  end
  if idx==1 then b.commonReady=true end
  b.library=idx+1
  return idx==#libraries
end

function M.ensureCommon(b)
  if b.commonReady or not loadJsonMaterialsFile or not Sim then return end
  if scenetree.findObject('trunk_chopped') and scenetree.findObject('wood_splinters') then
    b.commonReady=true;return
  end
  local path='/levels/east_coast_usa/art/shapes/trees/common/main.materials.json'
  if FS and FS:fileExists(path) then pcall(loadJsonMaterialsFile,path) end
  b.commonReady=true
end

function M.prepare(b,clock,speed,dt)
  b.created=0
  b.slow=(b.slow or 0)*.92+math.max(0,math.min(.05,dt)-.018)*.08
  if b.failed or not Sim or not createObject or clock<b.next or #b.pool>=128 then return end
  local key=order[b.cursor]
  if not key then return end
  if speed>.35 then
    if #b.active>0 or (b.slow or 0)>.008 then return end
  end
  b.cursor=b.cursor+1
  b.next=clock+(speed>.35 and (b.loaded[key] and .12 or .26) or .025)
  local ok,why=pcall(make,b,key)
  if not ok then b.failed=true;log('W','earth_breakable_pieces',tostring(why)) end
end

local function stopGeyserSound(g)
  if g and g.sfx then
    pcall(function() g.sfx:stop(); g.sfx:delete() end)
    g.sfx=nil
  end
end
local function startGeyserSound(x,y,z)
  if not Sim or type(createObject)~='function' or type(vec3)~='function' then return nil end
  local ok,e=pcall(function()
    local sfx=Sim.upcast(createObject('SFXEmitter'))
    if not sfx then return nil end
    sfx:setPosition(vec3(x,y,z+1.5))
    sfx:setField('track',0,'event:>Ambient>Water>River')
    sfx:setField('isLooping',0,'1')
    sfx:setField('is3D',0,'1')
    sfx:setField('referenceDistance',0,'12')
    sfx:setField('maxDistance',0,'70')
    sfx:setField('volume',0,'1.0')
    sfx.canSave=false
    sfx:registerObject(Sim.getUniqueName('EBHydrantWater'))
    sfx:play()
    return sfx
  end)
  return ok and e or nil
end

function M.clear(b)
  for i=1,#(b.geysers or {}) do stopGeyserSound(b.geysers[i]) end
  for i=1,#b.pool do pcall(function() b.pool[i].obj:delete() end) end
  b.pool={};b.byKey={};b.active={};b.geysers={}
end

function M.release(a)
  if not a then return end
  if a.stumpPiece then releaseSlot(a.stumpPiece);a.stumpPiece=nil end
end

local function travel(k,t)
  return (1-math.exp(-k*t))/k
end

local function landing(f)
  ensureScratch()
  local x=f.px+f.vx*f.range
  local y=f.py+f.vy*f.range
  _vRayP:set(x,y,f.z0+3.25)
  local ray=castRayStatic(_vRayP,_vRayD,8)
  if ray and ray>.02 and ray<7.98 then
    f.slope=(3.25-ray)/math.max(.01,f.range)
  end
  f.sampled=true
end

function M.ready(b)
  return not b.failed and b.loaded.splinter_shard and b.loaded.splinter_chips and b.loaded.stump_oak and b.loaded.branch_oak
end

local function resolveKey(b,key,fallback)
  if key and b.loaded[key] then return key end
  if fallback and b.loaded[fallback] then return fallback end
  return nil
end

local function freeActiveSlot(b,limit)
  if #b.active<limit then return true end
  local bestIdx,bestScore
  for i=1,#b.active do
    local f=b.active[i]
    local frac=f.t/math.max(.1,f.life)
    local score=frac+(f.stop and 1.0 or 0)+(f.chip and 0 or .15)
    if not bestScore or score>bestScore then bestScore=score;bestIdx=i end
  end
  if bestIdx then
    local f=table.remove(b.active,bestIdx)
    releaseSlot(f.e)
    return true
  end
  return false
end

local function spawnDebris(b,key,px,py,pz,vx,vy,vz,ground,size,az,spin,drag,grav,life,delay,chip,sx,sy)
  local e=acquire(b,key,false)
  if not e then return false end
  local air=(vz+math.sqrt(vz*vz+2*grav*math.max(0,pz-ground)))/grav
  local mat=e.mat
  if not mat then mat=MatrixF(true);e.mat=mat end
  b.active[#b.active+1]={
    e=e,px=px,py=py,pz=pz,vx=vx,vy=vy,vz=vz,z0=ground,
    size=size,t=-delay,az=az,spin=spin,
    life=math.min(life,air+.42),
    mat=mat,chip=chip,drag=drag,grav=grav,
    range=travel(drag,air),slope=0,phase=az*3.4,sx=sx,sy=sy,
    sampled=false,stop=nil,scale=nil
  }
  return true
end

local function emitBurst(b,prof,rootX,rootY,rootZ,axX,axY,axZ,dx,dy,floorZ,height,hb,rTrunk,hitSpeed,seed,isShock)
  local hit=math.min(1,math.max(0,(hitSpeed or 0)/30))
  local energy=hit*hit
  local limit=b.slow>.010 and 18 or b.slow>.004 and 28 or 42
  local added=0

  -- 1. Fresh-cut pale wood splinters bursting right at the break zone (bumper height!)
  local nSplinters
  if isShock then
    nSplinters=math.min(5,2+math.floor(hit*3.5))
  elseif prof.bush then
    nSplinters=2+math.floor(energy*2)
  elseif prof.dead then
    nSplinters=5+math.floor(energy*5)
  else
    nSplinters=math.max(3,math.min(7,math.floor(2.5+height*.18+energy*4.5)))
  end

  local splinterScale=math.max(.55,math.min(1.75,rTrunk/.15))
  local shardKey=resolveKey(b,'splinter_shard','splinter_chips')
  local chipKey=resolveKey(b,'splinter_chips','splinter_shard')

  for i=1,nSplinters do
    if not freeActiveSlot(b,limit) then break end
    local key=(i%2==1) and shardKey or chipKey
    if key then
      local az=i*2.39996+seed+rootX*.19+rootY*.31
      local x,y=math.cos(az),math.sin(az)
      local u=(i*.618034)%1
      local side=(x*dy-y*dx>=0 and 1 or -1)
      local fan=.52+.24*u
      local fx=x*(1-fan)+side*dy*fan
      local fy=y*(1-fan)-side*dx*fan
      local fn=math.sqrt(fx*fx+fy*fy)
      if fn>.001 then fx,fy=fx/fn,fy/fn end

      local bh=isShock and (.55+u*.95) or (math.max(.25,hb*.8)+u*math.min(1.25,height*.16))
      local px=rootX+axX*bh+fx*math.max(.18,rTrunk*1.1)
      local py=rootY+axY*bh+fy*math.max(.18,rTrunk*1.1)
      local pz=rootZ+axZ*bh
      local kick=(3.2+2.0*u)*(1+1.3*hit)
      local push=isShock and (-hit*(2.2+2.4*u)) or (hit*(3.8+3.2*u))
      local vx=fx*kick+dx*push
      local vy=fy*kick+dy*push
      local vz=1.5+hit*(2.2+2.8*u)+.8*u
      local size=splinterScale*(.80+.34*u)*(i%2==1 and 1.05 or .92)
      local delay=i<=2 and 0 or .012*u
      if spawnDebris(b,key,px,py,pz,vx,vy,vz,floorZ+.08,size,az,
        side*(11+8*u),.42,9.81,1.6+.25*u,delay,true,-fy,fx) then
        added=added+1
      end
    end
  end

  -- 2. Detached canopy branches & leaves shaking loose from the real crown zone
  local branchKey=resolveKey(b,prof.branch,'branch_oak')
  local nBranches
  if isShock then
    nBranches=prof.dead and 2 or math.min(5,2+math.floor(hit*3.5))
  elseif prof.dead then
    nBranches=math.max(2,math.min(4,math.floor(1.5+height*.14+energy*2.5)))
  elseif prof.bush then
    nBranches=math.max(3,math.min(6,math.floor(3+energy*3.5)))
  else
    nBranches=math.max(2,math.min(6,math.floor(1.5+height*.20+energy*4)))
  end

  local branchBaseScale=math.max(.45,math.min(1.25,height*.095))
  if prof.bush then branchBaseScale=math.max(.55,math.min(1.15,height*.18)) end

  for i=1,nBranches do
    if not freeActiveSlot(b,limit) then break end
    if branchKey then
      local az=(i+nSplinters)*2.39996+seed*1.3+rootX*.13+rootY*.23
      local x,y=math.cos(az),math.sin(az)
      local u=(i*.618034)%1
      local side=(x*dy-y*dx>=0 and 1 or -1)
      local fan=.60
      local fx=x*(1-fan)+side*dy*fan
      local fy=y*(1-fan)-side*dx*fan
      local fn=math.sqrt(fx*fx+fy*fy)
      if fn>.001 then fx,fy=fx/fn,fy/fn end

      local crownFrac=prof.crownStart+(prof.crownEnd-prof.crownStart)*(.58*u)
      local d=math.min(11.5,height)*crownFrac
      local size=branchBaseScale*(.78+.26*math.sin(az*3.7))
      local spread=math.min(2.0,size*.75)
      local px=rootX+axX*d+fx*spread
      local py=rootY+axY*d+fy*spread
      local pz=rootZ+axZ*d
      local kick=(isShock and 1.6 or 1.9)*(1+1.0*hit)
      local push=isShock and (.5*hit) or (hit*(1.8+1.3*u))
      local vx=fx*kick+dx*push
      local vy=fy*kick+dy*push
      local vz=isShock and (-.8-u*1.2) or (-.35+hit*(.55+.45*u)-u*1.1)
      local delay=.010+.045*u*(1-.45*hit)
      if spawnDebris(b,branchKey,px,py,pz,vx,vy,vz,floorZ+.12*size,size,az,
        (x+.25)*(prof.dead and 8.5 or 4.2),prof.dead and .55 or (1.35+.50*u),
        prof.dead and 9.81 or 9.2,2.0+.3*u,delay,false,-fy,fx) then
        added=added+1
      end
    end
  end

  b.emitted=(b.emitted or 0)+added
  return added
end

-- Plant a static jagged splintered stump tucked cleanly at 0.90*rTrunk right at the break root.
local function placeStump(b,a,prof,rTrunk,hb)
  if not prof.stump or hb<.22 then return end
  local stumpKey=resolveKey(b,prof.stump,'stump_oak')
  if not stumpKey then return end
  local stump=acquireStump(b,stumpKey)
  if not stump then return end
  ensureScratch()
  stump.owner=a
  a.stumpPiece=stump
  local rs=rTrunk*.90
  _vScale:set(rs,rs,hb)
  stump.obj:setScale(_vScale)
  local p=a.home:getColumn(3)
  local q=a.home:toQuatF()
  stump.obj:setPosRot(p.x,p.y,p.z,q.x,q.y,q.z,q.w)
  stump.obj:setHidden(false)
end

-- Emit splinters, canopy branches, and plant matching stump on breakaway.
-- Does NOT replace the native stock tree mesh!
function M.burst(b,a,rootX,rootY,rootZ,axX,axY,axZ,dx,dy)
  if not M.ready(b) or a.splintered then return false end
  a.splintered=true
  local ok,why=pcall(function()
    ensureScratch()
    local prof=M.profile(a.shape,a.group)
    local H=math.max(1.5,a.height or 8)
    local rTrunk=math.max(.042,math.min(.42,H*prof.rRatio))
    local hb=(prof.bush or H<3.8) and 0 or math.max(.26,math.min(.72,H*.048))
    b.seq=(b.seq or 0)+1
    a.splitSeq=b.seq
    a.trunkRadius=rTrunk
    a.profile=prof
    placeStump(b,a,prof,rTrunk,hb)
    local homePos=a.home.getColumn and a.home:getColumn(3) or a.home[4]
    local added=emitBurst(b,prof,rootX,rootY,rootZ,axX,axY,axZ,dx or 1,dy or 0,
      homePos.z,H,hb,rTrunk,a.hitSpeed or 12,a.i or 1,false)
    b.count=b.count+1
    if b.count<=8 then
      log('I','earth_breakable_pieces',string.format('Native %s H=%.1fm r=%.2fm hb=%.2fm %.1fm/s groups=%d active=%d',
        prof.key,H,rTrunk,hb,a.hitSpeed or 0,added,#b.active))
    end
  end)
  if not ok then
    M.release(a)
    b.failed=true
    log('W','earth_breakable_pieces',tostring(why))
    return false
  end
  return true
end

-- Emit debris for power poles, traffic lights, streetlights, bus stops, fire hydrants, fences & street furniture.
-- materialType: 'wood_pole' | 'wood_fence' | 'metal_pole' | 'metal_fence' | 'glass_shelter' | 'hydrant'
function M.burstProp(b,materialType,x,y,z,h,dx,dy,speed,seed)
  if not M.ready(b) then return 0 end
  local ok,added=pcall(function()
    local hit=math.min(1,math.max(0,(speed or 12)/30))
    local limit=b.slow>.010 and 18 or b.slow>.004 and 28 or 42
    local count=0
    local isWood=(materialType=='wood_pole' or materialType=='wood_fence')
    local isFence=(materialType=='wood_fence' or materialType=='metal_fence')
    local isShelter=(materialType=='glass_shelter')
    local isHydrant=(materialType=='hydrant')
    local k1,k2
    if isShelter then
      k1=resolveKey(b,'glass_shard','metal_debris')
      k2=resolveKey(b,'metal_debris','glass_shard')
    elseif isHydrant then
      k1=resolveKey(b,'water_spray','glass_shard')
      k2=resolveKey(b,'metal_debris','water_spray')
    elseif isWood then
      k1=resolveKey(b,'wood_plank','splinter_shard')
      k2=resolveKey(b,'splinter_chips','splinter_shard')
    else
      k1=resolveKey(b,'metal_debris','splinter_chips')
      k2=resolveKey(b,'glass_shard','metal_debris')
    end
    local n=isShelter and (6+math.floor(hit*4)) or isHydrant and (5+math.floor(hit*1.5)) or isFence and (4+math.floor(hit*3)) or (4+math.floor(hit*4))
    for i=1,n do
      if not freeActiveSlot(b,limit) then break end
      local key=(i%2==1) and k1 or k2
      if isShelter and i%3~=0 then key=k1 end -- mostly shattering safety glass!
      if isHydrant and i%3~=0 then key=k1 end -- mostly water spray bursts!
      if key then
        local az=i*2.39996+(seed or 1)+x*.17+y*.29
        local cx,cy=math.cos(az),math.sin(az)
        local u=(i*.618034)%1
        local side=(cx*dy-cy*dx>=0 and 1 or -1)
        local fan=.50+.25*u
        local fx=cx*(1-fan)+side*dy*fan
        local fy=cy*(1-fan)-side*dx*fan
        local fn=math.sqrt(fx*fx+fy*fy)
        if fn>.001 then fx,fy=fx/fn,fy/fn end
        local spreadR=isShelter and (1.1+.6*u) or .35
        local bh=isShelter and (.5+u*2.1) or isHydrant and (.4+u*.9) or isFence and (.35+u*1.1) or (i>n-2 and math.min(9,h*.85) or (.45+u*1.3))
        local px=x+fx*spreadR
        local py=y+fy*spreadR
        local pz=z+bh
        local kick=(isHydrant and (2.2+2.4*u) or (2.8+2.2*u))*(1+1.35*hit)
        local push=isHydrant and (hit*(1.8+1.8*u)) or (hit*(3.5+3.5*u))
        local vx=fx*kick+dx*push
        local vy=fy*kick+dy*push
        local vz=isHydrant and (5.5+4.5*u) or (1.6+hit*(2.2+2.6*u)+.7*u)
        local size=(isShelter and 1.25 or isHydrant and 1.15 or isFence and .95 or 1.05)*(.78+.36*u)
        if spawnDebris(b,key,px,py,pz,vx,vy,vz,z+.07,size,az,
          side*(10+9*u),isHydrant and .55 or .38,9.81,1.75+.35*u,i<=2 and 0 or .012*u,true,-fy,fx) then
          count=count+1
        end
      end
    end
    -- Fire hydrant: erupt a pulsing 6.5m high-pressure water geyser straight out of the broken main!
    if isHydrant then
      local gKey=resolveKey(b,'water_geyser',nil)
      if gKey then
        local e=acquire(b,gKey,false)
        if not e and #b.geysers>0 then
          local oldest=table.remove(b.geysers,1)
          stopGeyserSound(oldest)
          releaseSlot(oldest.e)
          e=acquire(b,gKey,false)
        end
        if e then
          local sfx=startGeyserSound(x,y,z)
          b.geysers[#b.geysers+1]={e=e,sfx=sfx,x=x,y=y,z=z,t=0,life=6.8,h=.92+math.min(.32,hit*.32),phase=(seed or 1)*1.7,lastScaleH=-1,lastScaleR=-1}
          count=count+1
        end
      end
    end
    b.emitted=(b.emitted or 0)+count
    return count
  end)
  return ok and added or 0
end

function M.shock(b,x,y,z,h,shape,group,dx,dy,speed,seed)
  if not M.ready(b) then return 0 end
  local ok,added=pcall(function()
    local prof=M.profile(shape,group)
    local H=math.max(2.0,h or 12)
    local rTrunk=math.max(.08,math.min(.52,H*prof.rRatio))
    return emitBurst(b,prof,x,y,z,0,0,1,dx,dy,z,H,.8,rTrunk,speed or 12,seed or 1,true)
  end)
  return ok and added or 0
end

function M.update(b,dt)
  local geysers=b.geysers
  if geysers and #geysers>0 then
    ensureScratch()
    for i=#geysers,1,-1 do
      local g=geysers[i]
      g.t=g.t+dt
      if g.t>=g.life then
        stopGeyserSound(g)
        releaseSlot(g.e)
        local last=#geysers
        if i~=last then geysers[i]=geysers[last] end
        geysers[last]=nil
      else
        local rise=math.min(1,g.t*5.0)
        local fall=math.min(1,(g.life-g.t)*.95)
        if g.sfx and fall<1 then pcall(function() g.sfx:setVolume(math.max(0.05,fall)) end) end
        local pulse=1+.06*math.sin(g.t*23+g.phase)+.04*math.cos(g.t*37)
        local hNow=math.max(.08,g.h*rise*fall*pulse)
        local rNow=(.65+.38*rise)*(.50+.50*fall)*(.95+.07*math.sin(g.t*19))
        local spin=g.t*8.5+g.phase
        local qz,qw=-math.sin(spin*.5),math.cos(spin*.5)
        local o=g.e.obj
        -- Throttle setScale() to avoid 120 Hz Torque3D bounds/octree rebuilds on translucent geysers
        if not g.shown or math.abs(hNow-(g.lastScaleH or -1))>=.04 or math.abs(rNow-(g.lastScaleR or -1))>=.04 then
          _vScale:set(rNow,rNow,hNow)
          o:setScale(_vScale)
          g.lastScaleH=hNow;g.lastScaleR=rNow
        end
        o:setPosRot(g.x,g.y,g.z,0,0,qz,qw)
        if not g.shown then o:setHidden(false);g.shown=true end
      end
    end
  end
  if #b.active==0 then return end
  ensureScratch()
  local rays=2
  local active=b.active
  for i=#active,1,-1 do
    local f=active[i]
    f.t=f.t+dt
    if f.t>=f.life then
      releaseSlot(f.e)
      local last=#active
      if i~=last then active[i]=active[last] end
      active[last]=nil
    elseif f.t>=0 then
      if rays>0 and not f.sampled and castRayStatic then
        landing(f);rays=rays-1
      end
      local t=f.t
      local d=travel(f.drag,t)
      local roll=t
      local z=f.pz+f.vz*t-.5*f.grav*t*t
      local ground=f.z0+math.min(d,f.range)*f.slope
      if not f.stop and z<=ground then
        f.stop=t;f.at=d;f.ground=ground
        f.rebound=math.min(2.0,math.max(.12,(f.grav*t-f.vz)*(f.chip and .28 or .11)))
        f.life=math.min(f.life,t+f.rebound*.22+.34)
      end
      if f.stop then
        local age=t-f.stop
        local skid=(1-math.exp(-age*11))*.034
        d=f.at+skid
        roll=f.stop+skid*3
        z=f.ground+math.max(0,age*(f.rebound-4.905*age))
      end
      local flutter=f.chip and 0 or .19*math.sin(roll*6+f.phase)*math.min(1,roll*2)
      local px=f.px+f.vx*d+f.sx*flutter
      local py=f.py+f.vy*d+f.sy*flutter
      local fade=math.min(1,(f.life-t)*3.6)
      local scale=f.size*fade*fade*(3-2*fade)
      local turn=travel(f.drag*.5,roll)
      local ex=.52+turn*(f.chip and 11.5 or 3.6)
      local ey=f.phase+flutter*1.8
      local ez=f.az+turn*f.spin
      local cx,sx=math.cos(ex*.5),math.sin(ex*.5)
      local cy,sy=math.cos(ey*.5),math.sin(ey*.5)
      local cz,sz=math.cos(ez*.5),math.sin(ez*.5)
      local qx=-(sx*cy*cz-cx*sy*sz)
      local qy=-(cx*sy*cz+sx*cy*sz)
      local qz=-(cx*cy*sz-sx*sy*cz)
      local qw=cx*cy*cz+sx*sy*sz
      local o=f.e.obj
      if not f.scale or math.abs(scale-f.scale)>=.035 then
        _vScale:set(scale,scale,scale)
        o:setScale(_vScale)
        if not f.scale then o:setHidden(false) end
        f.scale=scale
      end
      o:setPosRot(px,py,z,qx,qy,qz,qw)
    end
  end
end

return M
