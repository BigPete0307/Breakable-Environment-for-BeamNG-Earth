-- Breakable Environment for BeamNG.Earth (Standalone v1.0.3)
-- Uses BeamNG's exact native stock meshes in true 6-DOF JBeam rigid-body motion,
-- synchronized in onPreRender (zero 1-frame lag, zero width/size/texture pop),
-- with jagged stumps, fresh-cut wood splinters, canopy leaves, and breakable
-- power poles, traffic lights, streetlights, and fences.
local M={}
local U=require('earth_breakable/util')
local Physics=require('earth_breakable/tree_physics')
local Pieces=require('earth_breakable/tree_pieces')
local multiplayer=false
function M.isTrunk(id)return Physics.owns(id)end

-- All BeamNG.Earth tree groups (forest biomes + OSM mapped species groups)
local treeGroups={
  deciduous=true,conifer=true,pine_west=true,oak_west=true,palm=true,
  juniper=true,mediterranean=true,leafoff_n=true,leafoff_s=true,tropical=true,
  eucalyptus=true,poplar=true,
  oak=true,beech=true,birch=true,pine=true,fir=true,redwood=true,
  cypress=true,olive=true,holm_oak=true,
  deciduous_clump=true,conifer_clump=true,oak_west_clump=true,
  mediterranean_clump=true,eucalyptus_clump=true
}
-- Power poles & utility poles (giant 35m lattice pylons stay rooted)
local poleGroups={
  pole=true,hvpole=true,fr_wood_pole=true,eu_wood_pole=true,
  pole_concrete_recessed=true,polelamp=true
}
local woodPoles={pole=true,hvpole=true,fr_wood_pole=true,eu_wood_pole=true}
-- Traffic lights, streetlights, and rail crossing masts
local lightGroups={
  signal=true,signal_left=true,
  streetlight=true,streetlight_straight_mast=true,streetlight_double_arm=true,
  streetlight_high_mast=true,streetlight_pedestrian=true,
  eu_lamp_steel=true,eu_lamp_concrete=true,fr_lantern=true,
  rrcross=true,rrcross_eu=true,rrflash=true,rrflash_eu=true,
  rrgate=true,rrgate_l=true,rrgate_eu=true,rrgate_eu_l=true
}
-- Breakable yard & chain-link fences (guardrails, jersey barriers, noise walls stay solid)
local fenceGroups={fence=true,chainlink=true,sub_fence=true}
local woodFences={fence=true}
-- Bus stops / shelters (glass & steel frames), fire hydrants (with water geyser!), and street/park furniture
local shelterGroups={busshelter=true,busshelter_it=true,busshelter_jri=true,busshelter_wcu=true}
local hydrantGroups={hydrant=true,hydrant_eu=true}
local furnitureGroups={
  bench=true,bench_metal=true,bin=true,picnictable=true,picnicgrill=true,
  bikestand=true,bollard=true,postbox_us=true,postbox_eu=true,recyclebin=true,
  fr_j4_l=true,fr_j4_r=true
}
local woodFurniture={bench=true,picnictable=true}

local shrubs={shrub=true,desert_shrub=true,creosote=true}
local signs={stop=true,giveway=true,speed30=true,speed40=true,speed50=true,
  speed60=true,speed70=true,fr_signpost=true}
local other={}
local defaultGroups={'deciduous','conifer','shrub','rock'}

-- Reusable scratch objects for zero-allocation onPreRender hot paths
local _mPose,_mHidden,_vC0,_vC1,_vC2,_vPos,_vScale,_vRayP,_vRayD
local function ensureScratch()
  if not _vPos and vec3 then
    _vC0=vec3(1,0,0);_vC1=vec3(0,1,0);_vC2=vec3(0,0,1)
    _vPos=vec3(0,0,0);_vScale=vec3(1,1,1)
    _vRayP=vec3(0,0,0);_vRayD=vec3(0,0,-1)
  end
  if not _mPose and MatrixF then
    _mPose=MatrixF(true);_mHidden=MatrixF(true)
  end
end

local function matCol(m,i)
  return m.getColumn and m:getColumn(i) or m[i+1]
end

local function isFenceGroup(g)
  if fenceGroups[g] then return true end
  return type(g)=='string' and g:sub(1,9)=='fr_fence_' and g~='fr_fence_hedge'
end

local function isPoleOrLight(g)
  return poleGroups[g] or lightGroups[g]
end

local function isStreetFurniture(g)
  return shelterGroups[g] or hydrantGroups[g] or furnitureGroups[g] or false
end

local function classify(g,h,treesOn,propsOn)
  if not U.finite(h) or h<=0 then return end
  if treesOn then
    if treeGroups[g] then return h<=4.5 and 'sapling' or h<=7.5 and 'tree' or 'mature' end
    if shrubs[g] then return 'brush' end
    if (g=='rock' or g=='desert_rock') and h<=.85 then return 'stone' end
    if signs[g] and h<=3.6 then return 'sign' end
    if other[g] and h<=2 then return 'prop' end
  end
  if propsOn then
    if poleGroups[g] then return 'pole' end
    if lightGroups[g] then return 'light' end
    if isFenceGroup(g) then return 'fence' end
    if shelterGroups[g] then return 'shelter' end
    if hydrantGroups[g] then return 'hydrant' end
    if furnitureGroups[g] then return 'furniture' end
  end
end

local state,problem
local function warn(s)
  if type(log)=='function' then log('W','earth_breakable',tostring(s)) end
end
local function report(s)
  if type(log)=='function' then log('I','earth_breakable',s) end
end

local function buildCatalogHeights(T)
  local map={}
  local function addList(list)
    if type(list)~='table' then return end
    for i=1,#list do
      local e=list[i]
      if type(e)=='table' and type(e[1])=='string' and type(e[2])=='number' then
        local base=e[1]:match('([^/]+)$') or e[1]
        map[base]=e[2]
      end
    end
  end
  for g in pairs(treeGroups) do addList(T.CATALOG[g]) end
  for g in pairs(poleGroups) do addList(T.CATALOG[g]) end
  for g in pairs(lightGroups) do addList(T.CATALOG[g]) end
  for g in pairs(fenceGroups) do addList(T.CATALOG[g]) end
  for g in pairs(shelterGroups) do addList(T.CATALOG[g]) end
  for g in pairs(hydrantGroups) do addList(T.CATALOG[g]) end
  for g in pairs(furnitureGroups) do addList(T.CATALOG[g]) end
  addList(T.BARE)
  return map
end

local function actualHeight(s,t,i,fallbackH)
  local shape=t.madeShape and t.madeShape[i]
  local it=t.made and t.made[i]
  if shape and it and it.getScale then
    local base=shape:match('([^/]+)$') or shape
    local nom=s.catalogH and s.catalogH[base]
    if nom then
      local sc=it:getScale()
      if type(sc)=='number' and sc>.05 and sc<10 then
        return nom*sc
      end
    end
  end
  return fallbackH
end

-- Match Earth's exact shapeFile resource key (strip /./ variant spellings, keep .cdae
-- only if already compiled, otherwise .dae) so TSStatic hits BeamNG's ALREADY-LOADED
-- TSShape + pre-baked imposter cache with ZERO imposter rebuild stall!
local function canonicalShape(s,raw)
  if not raw then return nil end
  local cached=s.canonCache[raw]
  if cached then return cached end
  local p=raw
  while p:find('/./',1,true) do p=p:gsub('/%./','/') end
  local out=(p:sub(-5)=='.cdae' or p:sub(-4)=='.dae') and p or (p..'.dae')
  s.canonCache[raw]=out
  return out
end

local function markBreakableGroups(s)
  local T=s.T
  local changed=false
  local function takeOver(g)
    if T.CATALOG[g] and T.NO_COLLIDE[g]~=true then
      if not s.overrides[g] then s.overrides[g]={old=T.NO_COLLIDE[g]} end
      T.NO_COLLIDE[g]=true
      changed=true
    end
  end
  if s.treesOn then
    for g in pairs(treeGroups) do takeOver(g) end
  end
  if s.propsOn then
    for g in pairs(poleGroups) do takeOver(g) end
    for g in pairs(lightGroups) do takeOver(g) end
    for g in pairs(fenceGroups) do takeOver(g) end
    for g in pairs(shelterGroups) do takeOver(g) end
    for g in pairs(hydrantGroups) do takeOver(g) end
    for g in pairs(furnitureGroups) do takeOver(g) end
    for g in pairs(T.CATALOG) do
      if isFenceGroup(g) then takeOver(g) end
    end
  end
  if changed and next(T.debugTiles()) then
    if T.refresh then T.refresh() end
    s.wake=true
  end
end

local function connect(treesOn,propsOn)
  local ok,T=pcall(require,'beamngEarth/trees')
  local good,R=pcall(require,'beamngEarth/roads')
  local hasGeo,G=pcall(require,'beamngEarth/geotile')
  if not (ok and good and hasGeo and type(T)=='table' and type(R)=='table' and type(G)=='table'
    and type(G.apply)=='function' and type(T.debugTiles)=='function' and T.STRIDE==8
    and type(R.requestCollision)=='function' and type(T.CATALOG)=='table'
    and type(T.capsNow)=='table' and type(T.NO_COLLIDE)=='table'
    and type(T.groupOff)=='table' and type(T.ONE_SPELLING)=='table') then return end
  local ffi=T.FFI and package.loaded.ffi
  local packed=type(ffi)=='table' and type(ffi.new)=='function' and ffi.new or nil
  return {
    T=T,R=R,G=G,packed=packed,catalogH=buildCatalogHeights(T),
    treesOn=treesOn,propsOn=propsOn,
    overrides={},aliases={},tiles={},targets={},close={},effects={},
    nativePool={},nativeCount=0,canonCache={},warmedCanon={},
    pieces=Pieces.init(),
    hits=0,bends=0,propHits=0,near=0,solid=0,scan=0,reportAt=1,
    discover=0,clock=0,queue={},cursor=1,dirty=false,nextRequest=0,
    preRenderUsed=false
  }
end

local function sync(s)
  local T=s.T
  for g,name in pairs(s.aliases) do
    T.CATALOG[name]=T.CATALOG[g]
    T.NO_COLLIDE[name]=true
    T.capsNow[name]=T.capsNow[g]
    T.ONE_SPELLING[name]=T.ONE_SPELLING[g] or g:sub(1,5)=='speed' or nil
    if T.groupOff[name]~=T.groupOff[g] then
      T.groupOff[name]=T.groupOff[g]
      for t,k in pairs(s.tiles) do if k.ids[g] then t.pending=true;t.scan=nil end end
    end
  end
end

local function rescan(t)
  t.pending=true;t.scan=nil;t.farScan=nil;t.hasGroup=nil
end

local function detach(t,k)
  if k.flat and t.f==k.flat then
    t.f=k.original;t.groups=k.groups;rescan(t)
  end
end

local function buildTileGrid(t,k,f,stride)
  local rows=k.rows
  local nr=#rows
  if nr<=96 or t.geo then return end
  local minX,minY,maxX,maxY=1e18,1e18,-1e18,-1e18
  for j=1,nr do
    local b=(rows[j]-1)*stride
    local x,y=f[b+2],f[b+3]
    if x<minX then minX=x end
    if x>maxX then maxX=x end
    if y<minY then minY=y end
    if y>maxY then maxY=y end
  end
  local spanX=math.max(1,maxX-minX)
  local spanY=math.max(1,maxY-minY)
  local invX,invY=4/spanX,4/spanY
  local cells={}
  for c=1,16 do cells[c]={} end
  for j=1,nr do
    local rowIdx=rows[j]
    local b=(rowIdx-1)*stride
    local cx=math.min(3,math.max(0,math.floor((f[b+2]-minX)*invX)))
    local cy=math.min(3,math.max(0,math.floor((f[b+3]-minY)*invY)))
    local bucket=cells[cy*4+cx+1]
    bucket[#bucket+1]=rowIdx
  end
  k.grid={minX=minX,minY=minY,invX=invX,invY=invY,cells=cells}
end

local function prepare(s,t)
  local T=s.T
  local stride,n=t.s,t.n
  if type(n)~='number' or n<1 or n>32768 or type(stride)~='number' or stride<8 or stride>32
    or not t.f or type(t.solid)~='table' or type(t.made)~='table' then return end
  local groups=t.groups or defaultGroups
  local k={groups=t.groups,ids={},rows={},waiting={}}
  local f=t.f
  local names
  for i=1,n do
    local b=(i-1)*stride
    local g=groups[f[b+1]+1]
    local h=f[b+7]
    local kind=classify(g,h,s.treesOn,s.propsOn)
    if kind and T.CATALOG[g] then
      if not T.NO_COLLIDE[g] then
        if not names then
          names=U.shallow(groups)
          k.original=f
          local flat=s.packed and type(f)=='cdata' and s.packed('double[?]',n*stride+1) or {}
          for j=1,n*stride do flat[j]=f[j] end
          k.flat=flat
        end
        local id=k.ids[g]
        if not id then
          local name='eb100_soft_'..g
          if not s.aliases[g] and (T.CATALOG[name] or T.NO_COLLIDE[name]) then error('Duplicate Earth group '..name) end
          s.aliases[g]=name
          id=#names;names[id+1]=name;k.ids[g]=id
        end
        k.flat[b+1]=id
      end
      if t.solid[i] then k.waiting[i]=true end
      if kind~='stone' and kind~='brush' then k.rows[#k.rows+1]=i end
    end
  end
  buildTileGrid(t,k,f,stride)
  s.tiles[t]=k
  if names then
    sync(s)
    t.f=k.flat;t.groups=names
  end
  if next(k.waiting) then
    rescan(t)
    s.waiting=true
    if T.refreshNear then T.refreshNear(t.anchor,t.cx,t.cy,1) end
  end
end

local function valid(t)
  return not (t.drop or t.ghost or t.flush or t.moved) and U.finite(t.cx) and U.finite(t.cy)
end

local function range2(t,p)
  local half=t.half or 128
  local x=math.max(0,math.abs(p.x-t.cx)-half)
  local y=math.max(0,math.abs(p.y-t.cy)-half)
  return x*x+y*y
end

local function stream(s,tiles,p)
  local q={}
  markBreakableGroups(s)
  sync(s)
  for t,k in pairs(s.tiles) do
    if tiles[t.id]~=t or t.drop or t.ghost or range2(t,p)>480^2 then
      if next(k.waiting) then s.dirty=true end
      detach(t,k);s.tiles[t]=nil
    end
  end
  for _,t in pairs(tiles) do
    if t.forestId then s.materialsReady=true end
    if not s.tiles[t] and t.id and valid(t) then
      local d=range2(t,p)
      if d<=340^2 then q[#q+1]={t=t,d=d} end
    end
  end
  table.sort(q,function(a,b)return a.d<b.d end)
  s.queue=q;s.cursor=1
end

local function settle(s)
  if not s.waiting and not s.wake then return end
  local remaining=false
  for t,k in pairs(s.tiles) do
    for i in pairs(k.waiting) do
      if t.solid[i] then remaining=true
      else k.waiting[i]=nil;s.dirty=true end
    end
  end
  s.waiting=remaining
  if s.wake and not remaining and not s.queue[s.cursor] then s.wake=false;s.dirty=true end
end

local function scanRow(s,t,k,f,groups,pl,px,py,i,list,close,nList,nClose,near,solid)
  if t.made[i] then
    local b=(i-1)*t.s
    local x,y,z=f[b+2],f[b+3],f[b+4]
    if pl then x,y,z=s.G.apply(pl,x,y,z) end
    local dx,dy=x-px,y-py
    local d2=dx*dx+dy*dy
    if d2<=3025 then -- 55^2
      local h=f[b+7]
      local g=groups[f[b+1]+1]
      local isTree=s.treesOn and treeGroups[g] or false
      local isPole=s.propsOn and isPoleOrLight(g) or false
      local isFence=s.propsOn and isFenceGroup(g) or false
      local isFurn=s.propsOn and isStreetFurniture(g) or false
      local isShelter=s.propsOn and shelterGroups[g] or false
      local isHydrant=s.propsOn and hydrantGroups[g] or false
      if isTree or isPole or isFence or isFurn then
        near=near+1
        if t.solid[i] then
          solid=solid+1
          if not k.waiting[i] then k.waiting[i]=true;s.waiting=true;rescan(t) end
        end
      end
      if not t.solid[i] then
        local cache=k.cache
        if not cache then cache={};k.cache=cache end
        local q=cache[i]
        local shape=t.madeShape and t.madeShape[i]
        if not q or q.h~=h or q.group~=g or q.shape~=shape then
          local ah=(isTree or isPole or isFurn) and actualHeight(s,t,i,h) or h
          local radius=(isTree or isPole) and math.max(.22,Physics.dimensions(ah,shape,g).r)
            or (isShelter and 1.35) or (isHydrant and .28)
            or (g=='picnictable' and .95) or (g=='bikestand' and 1.2)
            or (isFurn and .42) or (isFence and .35 or .11)
          local fLen=isFence and (g=='fence' and 2.7 or (g=='chainlink' or g=='sub_fence') and 1.02 or 1.4)
            or (isShelter and 1.75) or (g=='bikestand' and 2.0) or ((g=='bench' or g=='bench_metal' or g=='picnictable') and .95) or 0
          q={
            h=h,actualH=ah,group=g,shape=shape,
            tree=isTree,pole=isPole,fence=isFence,furn=isFurn,shelter=isShelter,hydrant=isHydrant,fenceHalf=fLen,
            radius=radius,kind=classify(g,h,s.treesOn,s.propsOn),tile=t,i=i
          }
          cache[i]=q
        end
        q.x,q.y,q.z=x,y,z
        nList=nList+1;list[nList]=q
        if d2<=784 then nClose=nClose+1;close[nClose]=q end -- 28^2
      end
    end
  end
  return nList,nClose,near,solid
end

local function targets(s,tiles,p)
  local list,close=s.targets,s.close
  local nList,nClose,near,solid=0,0,0,0
  local px,py=p.x,p.y
  for t,k in pairs(s.tiles) do
    if tiles[t.id]==t and valid(t) and range2(t,p)<=3025 then
      local f=k.original or t.f
      local groups=k.groups or defaultGroups
      local pl=t.geo and (t.madePl or t.pl)
      local grid=k.grid
      if grid then
        local c0x=math.min(3,math.max(0,math.floor((px-55-grid.minX)*grid.invX)))
        local c1x=math.min(3,math.max(0,math.floor((px+55-grid.minX)*grid.invX)))
        local c0y=math.min(3,math.max(0,math.floor((py-55-grid.minY)*grid.invY)))
        local c1y=math.min(3,math.max(0,math.floor((py+55-grid.minY)*grid.invY)))
        local cells=grid.cells
        for cy=c0y,c1y do
          for cx=c0x,c1x do
            local bucket=cells[cy*4+cx+1]
            for j=1,#bucket do
              nList,nClose,near,solid=scanRow(s,t,k,f,groups,pl,px,py,bucket[j],list,close,nList,nClose,near,solid)
            end
          end
        end
      else
        local rows=k.rows
        for j=1,#rows do
          nList,nClose,near,solid=scanRow(s,t,k,f,groups,pl,px,py,rows[j],list,close,nList,nClose,near,solid)
        end
      end
    end
  end
  for j=nList+1,#list do list[j]=nil end
  for j=nClose+1,#close do close[j]=nil end
  s.scanX=px;s.scanY=py;s.near=near;s.solid=solid
end

-- =====================================================================
-- NATIVE STOCK MESH POOLING (zero fake replacement meshes, zero pop!)
-- =====================================================================
local function discardMesh(m)
  pcall(function() m:delete() end)
end

local function freshNative(canon)
  local m=createObject('TSStatic')
  if not m then return nil end
  local ok,reason=pcall(function()
    m.canSave=false
    m.hidden=true
    m.useInstanceRenderData=false
    m:setField('shapeName',0,canon)
    m:setField('collisionType',0,'None')
    m:setField('decalType',0,'None')
    m:setField('dynamic',0,'1')
    local tag=Sim.getUniqueName('EBNative')
    m:registerObject(tag)
    assert(scenetree.findObject(tag),'native moving mesh unavailable')
    if scenetree.MissionGroup then
      pcall(function() scenetree.MissionGroup:addObject(m) end)
    end
  end)
  if not ok then discardMesh(m);warn('Native shape failed '..tostring(canon)..': '..tostring(reason));return nil end
  return m
end

local function releaseNativeMesh(s,a,reuse)
  local m=a.mesh
  if not m then return end
  a.mesh=nil
  local canon=a.canon
  if reuse and s and canon and s.nativeCount<32 and pcall(function() m:setHidden(true) end) then
    local bucket=s.nativePool[canon]
    if not bucket then bucket={};s.nativePool[canon]=bucket end
    bucket[#bucket+1]=m
  else
    discardMesh(m)
    if s then s.nativeCount=math.max(0,s.nativeCount-1) end
  end
end

local function acquireNativeMesh(s,rawName)
  if not Sim or not createObject or not rawName then return nil,nil end
  local canon=canonicalShape(s,rawName)
  if not canon then return nil,nil end
  local bucket=s.nativePool[canon]
  if bucket and #bucket>0 then
    local m=bucket[#bucket]
    bucket[#bucket]=nil
    return m,canon
  end
  local m=freshNative(canon)
  if m then s.nativeCount=s.nativeCount+1 end
  return m,canon
end

-- Passively pre-warm 1 unique nearby canonical native shape at a time ONLY after
-- genuinely parked (>= 1.2s at rest), so brief braking stops never hitch.
local function warmNativePool(s,t)
  if not Sim or not createObject or t.speed>.15 or (s.parkedFor or 0)<1.2 or s.nativeCount>=20 or s.clock<(s.warmAt or 0) then return end
  s.warmAt=s.clock+.28
  local p=t.pos
  local choice,best
  local list=s.targets
  for i=1,#list do
    local q=list[i]
    if (q.tree and not Physics.dimensions(q.actualH or q.h,q.shape,q.group).fixed) or q.pole or q.fence or q.furn then
      local raw=q.shape or (q.tile.madeShape and q.tile.madeShape[q.i])
      if raw then
        local canon=canonicalShape(s,raw)
        if canon and not s.warmedCanon[canon] then
          local d=(q.x-p.x)^2+(q.y-p.y)^2
          if not best or d<best then choice=canon;best=d end
        end
      end
    end
  end
  if choice then
    s.warmedCanon[choice]=true
    local m=freshNative(choice)
    if m then
      s.nativeCount=s.nativeCount+1
      local bucket=s.nativePool[choice]
      if not bucket then bucket={};s.nativePool[choice]=bucket end
      bucket[#bucket+1]=m
    end
  end
end

-- =====================================================================
-- 6-DOF MATRIX COMPOSITION (ZERO ALLOCATION IN onPreRender!)
-- =====================================================================
local function cacheHome(a)
  local c0,c1,c2=matCol(a.home,0),matCol(a.home,1),matCol(a.home,2)
  a.h00,a.h10,a.h20=c0.x,c0.y,c0.z
  a.h01,a.h11,a.h21=c1.x,c1.y,c1.z
  a.h02,a.h12,a.h22=c2.x,c2.y,c2.z
  -- Current 6-DOF body orientation starts at identity
  a.b00,a.b10,a.b20=1,0,0
  a.b01,a.b11,a.b21=0,1,0
  a.b02,a.b12,a.b22=0,0,1
end

-- Compose world matrix = R_body * R_home at position (a.bx, a.by, a.bz).
-- Columns of R_body: X=(b00,b10,b20), Y=(b01,b11,b21), Z=(b02,b12,b22).
local function buildWorldMatrix(a)
  ensureScratch()
  local r00,r10,r20=a.b00,a.b10,a.b20
  local r01,r11,r21=a.b01,a.b11,a.b21
  local r02,r12,r22=a.b02,a.b12,a.b22
  local h00,h10,h20=a.h00,a.h10,a.h20
  local h01,h11,h21=a.h01,a.h11,a.h21
  local h02,h12,h22=a.h02,a.h12,a.h22

  local c0x=r00*h00+r01*h10+r02*h20
  local c0y=r10*h00+r11*h10+r12*h20
  local c0z=r20*h00+r21*h10+r22*h20

  local c1x=r00*h01+r01*h11+r02*h21
  local c1y=r10*h01+r11*h11+r12*h21
  local c1z=r20*h01+r21*h11+r22*h21

  local c2x=r00*h02+r01*h12+r02*h22
  local c2y=r10*h02+r11*h12+r12*h22
  local c2z=r20*h02+r21*h12+r22*h22

  if Sim then
    _vC0:set(c0x,c0y,c0z);_vC1:set(c1x,c1y,c1z);_vC2:set(c2x,c2y,c2z)
    _vPos:set(a.bx,a.by,a.bz)
    _mPose:setColumn(0,_vC0);_mPose:setColumn(1,_vC1);_mPose:setColumn(2,_vC2)
    _mPose:setPosition(_vPos)
    return _mPose
  end
  local m=MatrixF(true)
  m:setColumn(0,vec3(c0x,c0y,c0z))
  m:setColumn(1,vec3(c1x,c1y,c1z))
  m:setColumn(2,vec3(c2x,c2y,c2z))
  m:setPosition(vec3(a.bx,a.by,a.bz))
  return m
end

-- Helper for simple tilt-around-base (signs, overflow fallback, bend)
local function setBodyTilt(a,dx,dy,theta)
  local c,v=math.cos(theta),math.sin(theta)
  local omc=1-c
  a.b00,a.b10,a.b20=1-omc*dx*dx,-omc*dx*dy,-v*dx
  a.b01,a.b11,a.b21=-omc*dx*dy,1-omc*dy*dy,-v*dy
  a.b02,a.b12,a.b22=v*dx,v*dy,c
end

local function live(a,tiles)
  local t=tiles[a.tile.id]
  return t and t.made==a.tile.made and t.forestId==a.forest and t.made[a.i]==a.it
end

local function writeForest(a,matrix,scale)
  local obj=scenetree.findObjectById(a.forest)
  if not obj then return false end
  local fd=obj:getData()
  local it=a.it
  local changed=fd:updateItem(it:getKey(),it:getPosition(),it:getData(),matrix,scale or it:getScale(),it:getUid())
  if not changed or type(changed)=='boolean' then return false end
  a.it=changed
  a.tile.made[a.i]=changed
  return true
end

local function hideOriginal(a)
  ensureScratch()
  local pos=a.it:getPosition()
  if Sim then
    _vC0:set(a.h00,a.h10,a.h20);_vC1:set(a.h01,a.h11,a.h21);_vC2:set(a.h02,a.h12,a.h22)
    _vPos:set(pos.x,pos.y,pos.z-4)
    _mHidden:setColumn(0,_vC0);_mHidden:setColumn(1,_vC1);_mHidden:setColumn(2,_vC2)
    _mHidden:setPosition(_vPos)
    if not writeForest(a,_mHidden,.001) then error('Forest handoff failed') end
  else
    local hidden=a.home*MatrixF(true)
    hidden:setPosition(vec3(pos.x,pos.y,pos.z-4))
    if not writeForest(a,hidden,.001) then error('Forest handoff failed') end
  end
end

-- Zero-allocation 3x3 rotation matrix -> Torque3D/BeamNG QuatF (verified exact match to MatrixF:toQuatF()).
-- Matrix columns: C0=(m00,m10,m20), C1=(m01,m11,m21), C2=(m02,m12,m22).
local function matToQuatT3D(m00,m10,m20,m01,m11,m21,m02,m12,m22)
  local tr=m00+m11+m22
  local qx,qy,qz,qw
  if tr>0 then
    local s=math.sqrt(tr+1)*2
    qw=.25*s;qx=(m21-m12)/s;qy=(m02-m20)/s;qz=(m10-m01)/s
  elseif m00>m11 and m00>m22 then
    local s=math.sqrt(1+m00-m11-m22)*2
    qw=(m21-m12)/s;qx=.25*s;qy=(m01+m10)/s;qz=(m02+m20)/s
  elseif m11>m22 then
    local s=math.sqrt(1+m11-m00-m22)*2
    qw=(m02-m20)/s;qx=(m01+m10)/s;qy=.25*s;qz=(m12+m21)/s
  else
    local s=math.sqrt(1+m22-m00-m11)*2
    qw=(m10-m01)/s;qx=(m02+m20)/s;qy=(m12+m21)/s;qz=.25*s
  end
  return -qx,-qy,-qz,qw
end

-- Compose world rotation C = R_body * R_home and apply directly via dynamic TSStatic:setPosRot
-- (zero userdata allocation, matches tduBigPete.lua 120 FPS dynamic rendering path!).
local function applyNativePose(m,a)
  local r00,r10,r20=a.b00,a.b10,a.b20
  local r01,r11,r21=a.b01,a.b11,a.b21
  local r02,r12,r22=a.b02,a.b12,a.b22
  local h00,h10,h20=a.h00,a.h10,a.h20
  local h01,h11,h21=a.h01,a.h11,a.h21
  local h02,h12,h22=a.h02,a.h12,a.h22

  local c0x=r00*h00+r01*h10+r02*h20
  local c0y=r10*h00+r11*h10+r12*h20
  local c0z=r20*h00+r21*h10+r22*h20

  local c1x=r00*h01+r01*h11+r02*h21
  local c1y=r10*h01+r11*h11+r12*h21
  local c1z=r20*h01+r21*h11+r22*h21

  local c2x=r00*h02+r01*h12+r02*h22
  local c2y=r10*h02+r11*h12+r12*h22
  local c2z=r20*h02+r21*h12+r22*h22

  local qx,qy,qz,qw=matToQuatT3D(c0x,c0y,c0z,c1x,c1y,c1z,c2x,c2y,c2z)
  m:setPosRot(a.bx,a.by,a.bz,qx,qy,qz,qw)
end

-- Attach the EXACT native stock BeamNG mesh at its EXACT original scale & 6-DOF pose!
local function attachNative(s,a)
  local raw=a.shape or (a.tile.madeShape and a.tile.madeShape[a.i])
  if not raw or not Sim or not createObject then return false end
  local m,canon=acquireNativeMesh(s,raw)
  if not m then return false end
  ensureScratch()
  a.mesh=m;a.canon=canon;a.shape=raw
  a.scale=a.scale or a.it:getScale()
  _vScale:set(a.scale,a.scale,a.scale)
  m:setScale(_vScale)
  applyNativePose(m,a)
  m:setHidden(false)
  hideOriginal(a)
  return true
end

-- Commit a settled fallen native tree/pole/fence back into BeamNG's Forest and recycle its TSStatic!
local function settleNative(s,a)
  if not a.mesh then return end
  local m=buildWorldMatrix(a)
  if writeForest(a,m,a.scale) then
    releaseNativeMesh(s,a,true)
  end
end

function M.rendered(tile,i)
  if state then
    local fx=state.effects
    for j=1,#fx do
      local a=fx[j]
      if a.tile==tile and a.i==i then return a.mesh or tile.made[i] end
    end
  end
  return tile.made[i]
end

local function applyPose(s,a,isReset)
  if isReset then
    return writeForest(a,a.home,a.scale)
  end
  if Sim and a.physical and not a.fallback then
    if not a.mesh then
      if not attachNative(s,a) then
        a.fallback=true
      else
        return true
      end
    else
      applyNativePose(a.mesh,a)
      return true
    end
  end
  local matrix=buildWorldMatrix(a)
  return writeForest(a,matrix,a.scale)
end

local function restore(s,a,tiles)
  releaseNativeMesh(s,a,true)
  Pieces.release(a)
  if live(a,tiles) then
    local ok,done=pcall(applyPose,s,a,true)
    if not ok or not done then warn('Could not reset a streamed prop') end
  end
end

-- Fire appropriate native-textured impact debris (wood splinters/stump/leaves, bus stop glass, hydrant water geyser, or metal/wood)
local function emitImpactFX(s,a,rx,ry,rz,ax,ay,az,dx,dy)
  if not Sim or a.splintered or not Pieces.ready(s.pieces) then return end
  if a.isTree then
    Pieces.burst(s.pieces,a,rx,ry,rz,ax,ay,az,dx,dy)
    s.direct=(s.direct or 0)+1
  elseif a.isPole then
    a.splintered=true
    local mat=woodPoles[a.group] and 'wood_pole' or 'metal_pole'
    Pieces.burstProp(s.pieces,mat,rx,ry,rz,a.height,dx,dy,a.hitSpeed,a.i)
  elseif a.isShelter then
    a.splintered=true
    Pieces.burstProp(s.pieces,'glass_shelter',rx,ry,rz,a.height,dx,dy,a.hitSpeed,a.i)
  elseif a.isHydrant then
    a.splintered=true
    pcall(function()
      if Engine and Engine.Audio and type(Engine.Audio.playOnce)=='function' then
        local pos3=vec3(rx,ry,rz)
        Engine.Audio.playOnce('AudioDefault3D','event:>Destruction>Vehicle>vehicle_part_impact',{position=pos3})
        Engine.Audio.playOnce('AudioDefault3D','event:>Destruction>Vehicle>vehicle_part_break',{position=pos3})
      end
    end)
    Pieces.burstProp(s.pieces,'hydrant',rx,ry,rz,a.height,dx,dy,a.hitSpeed,a.i)
  elseif a.isFurn then
    a.splintered=true
    local mat=woodFurniture[a.group] and 'wood_fence' or 'metal_fence'
    Pieces.burstProp(s.pieces,mat,rx,ry,rz,a.height,dx,dy,a.hitSpeed,a.i)
  elseif a.isFence then
    a.splintered=true
    local mat=woodFences[a.group] and 'wood_fence' or 'metal_fence'
    Pieces.burstProp(s.pieces,mat,rx,ry,rz,a.height,dx,dy,a.hitSpeed,a.i)
  end
end

-- =====================================================================
-- LIVE 6-DOF JBEAM TRACKING (called from onPreRender — ZERO 1-frame lag!)
-- =====================================================================
local function follow6DOF(s,tiles,body,lx,ly,lz,r00,r10,r20,r01,r11,r21,r02,r12,r22,travel,dtVis)
  local q=body.q
  local a=body.view
  if not a then
    local it=q.tile.made[q.i]
    if not it or not it.getTransform then return false end
    local home=it:getTransform()*MatrixF(true)
    a={
      tile=q.tile,i=q.i,forest=q.tile.forestId,it=it,home=home,
      x=q.x,y=q.y,bx=q.x,by=q.y,bz=q.z,
      vx=0,vy=0,vz=0,wx=0,wy=0,wz=0,
      down=false,physical=true,dx=1,dy=0,
      isTree=q.tree==true,isPole=q.pole==true,isFence=false,
      height=q.actualH or q.h,group=q.group,shape=q.shape,
      body=body,hitSpeed=body.hitSpeed,travel=travel
    }
    cacheHome(a)
    body.view=a
    s.effects[#s.effects+1]=a
    s.bends=s.bends+1
  end
  if not live(a,tiles) then return false end
  a.travel=travel

  local frame=math.min(.05,math.max(0,dtVis or s.dt or .016))
  local bx=lx-r02*.09
  local by=ly-r12*.09
  local bz=lz-r22*.09

  -- Track 3D linear & angular velocity for seamless 6-DOF handoff if JBeam body is needed ahead
  if a.hasPrev and frame>.0005 then
    local inv=1/frame
    a.vx=a.vx*.6+((bx-a.bx)*inv)*.4
    a.vy=a.vy*.6+((by-a.by)*inv)*.4
    a.vz=a.vz*.6+((bz-a.bz)*inv)*.4
    -- Exact 3D angular velocity from skew-symmetric part of (R_now * R_prev^T)
    -- M_ij = sum_k R_now(i,k) * R_prev(j,k); w = 0.5/dt * (M32-M23, M13-M31, M21-M12)
    local m32=r20*a.b10+r21*a.b11+r22*a.b12
    local m23=r10*a.b20+r11*a.b21+r12*a.b22
    local m13=r00*a.b20+r01*a.b21+r02*a.b22
    local m31=r20*a.b00+r21*a.b01+r22*a.b02
    local m21=r10*a.b00+r11*a.b01+r12*a.b02
    local m12=r00*a.b10+r01*a.b11+r02*a.b12
    local halfInv=.5*inv
    a.wx=a.wx*.6+((m32-m23)*halfInv)*.4
    a.wy=a.wy*.6+((m13-m31)*halfInv)*.4
    a.wz=a.wz*.6+((m21-m12)*halfInv)*.4
  end
  a.hasPrev=true

  -- Store exact 6-DOF JBeam pose directly — ZERO lag filter, ZERO gimbal flip!
  a.bx,a.by,a.bz=bx,by,bz
  a.x,a.y=lx,ly
  a.b00,a.b10,a.b20=r00,r10,r20
  a.b01,a.b11,a.b21=r01,r11,r21
  a.b02,a.b12,a.b22=r02,r12,r22

  local lat=math.sqrt(r02*r02+r12*r12)
  if lat>.0001 then a.dx,a.dy=r02/lat,r12/lat end

  if not body.fallen and (travel>.35 or r22<.88) then
    body.fallen=true
    if a.isPole then s.propHits=s.propHits+1 else s.hits=s.hits+1 end
    s.bends=math.max(0,s.bends-1)
  end

  -- Trigger splinters / stump / canopy leaves / metal shards cleanly on firm breakaway
  if Sim and not a.splintered and (travel>.08 or r22<.985 or (a.hitSpeed or 0)>=4.5) then
    emitImpactFX(s,a,lx,ly,lz,r02,r12,r22,a.dx,a.dy)
  end

  -- Suppress redundant writes only when genuinely stationary
  local still=false
  if a.lR22 then
    local da=(r02-a.lR02)^2+(r12-a.lR12)^2+(r22-a.lR22)^2
    local dl=(lx-a.lLx)^2+(ly-a.lLy)^2+(lz-a.lLz)^2
    still=da<1e-10 and dl<1e-8
  end
  if still then
    a.stillSince=a.stillSince or s.clock
    if s.clock-a.stillSince>.14 then
      if r22<.35 then a.down=true;settleNative(s,a) end
      return true
    end
  else
    a.stillSince=nil
  end
  a.lR02,a.lR12,a.lR22=r02,r12,r22
  a.lLx,a.lLy,a.lLz=lx,ly,lz

  if not applyPose(s,a,false) then error('Could not move native model with its trunk') end
  return true
end

local function onGiantShock(s,q,p,impactSpeed)
  local dx,dy=q.x-p.x,q.y-p.y
  local n=math.sqrt(dx*dx+dy*dy)
  if n>.001 then dx,dy=dx/n,dy/n else dx,dy=p.fx,p.fy end
  local shape=q.shape or (q.tile.madeShape and q.tile.madeShape[q.i])
  Pieces.shock(s.pieces,q.x,q.y,q.z,q.actualH or q.h,shape,q.group,dx,dy,impactSpeed,q.i)
end

-- =====================================================================
-- FULL 6-DOF RIGID-BODY CONTINUATION (seamless JBeam handoff & fences!)
-- =====================================================================
-- Left-multiply a.b by Rodrigues rotation exp([w*dt]_x) and re-orthonormalize.
local function rotateBody6DOF(a,wx,wy,wz,dt)
  local wlen=math.sqrt(wx*wx+wy*wy+wz*wz)
  local ang=wlen*dt
  if ang<1e-7 then return end
  local ux,uy,uz=wx/wlen,wy/wlen,wz/wlen
  local c,sn=math.cos(ang),math.sin(ang)
  local omc=1-c
  local d00=c+ux*ux*omc;     local d01=ux*uy*omc-uz*sn; local d02=ux*uz*omc+uy*sn
  local d10=uy*ux*omc+uz*sn; local d11=c+uy*uy*omc;     local d12=uy*uz*omc-ux*sn
  local d20=uz*ux*omc-uy*sn; local d21=uz*uy*omc+ux*sn; local d22=c+uz*uz*omc

  local b00,b10,b20=a.b00,a.b10,a.b20
  local b01,b11,b21=a.b01,a.b11,a.b21
  local b02,b12,b22=a.b02,a.b12,a.b22

  -- New Z and Y, then Gram-Schmidt orthonormalize
  local zx=d00*b02+d01*b12+d02*b22
  local zy=d10*b02+d11*b12+d12*b22
  local zz=d20*b02+d21*b12+d22*b22
  local zl=math.sqrt(zx*zx+zy*zy+zz*zz)
  if zl>1e-6 then zx,zy,zz=zx/zl,zy/zl,zz/zl end

  local xx=d00*b00+d01*b10+d02*b20
  local xy=d10*b00+d11*b10+d12*b20
  local xz=d20*b00+d21*b10+d22*b20
  local yx=zy*xz-zz*xy
  local yy=zz*xx-zx*xz
  local yz=zx*xy-zy*xx
  local yl=math.sqrt(yx*yx+yy*yy+yz*yz)
  if yl>1e-6 then
    yx,yy,yz=yx/yl,yy/yl,yz/yl
    xx=yy*zz-yz*zy;xy=yz*zx-yx*zz;xz=yx*zy-yy*zx
    a.b00,a.b10,a.b20=xx,xy,xz
    a.b01,a.b11,a.b21=yx,yy,yz
    a.b02,a.b12,a.b22=zx,zy,zz
  end
end

local function beginFreeFall6DOF(a)
  ensureScratch()
  local ground=matCol(a.home,3).z
  if castRayStatic and _vRayP then
    _vRayP:set(a.bx,a.by,a.bz+1.8)
    local hit=castRayStatic(_vRayP,_vRayD,16)
    if hit and hit>.05 and hit<15.95 then ground=a.bz+1.8-hit end
  end
  local r=a.trunkRadius or .15
  a.free6=true
  a.groundZ=ground+r*.65
  local spd=math.sqrt(a.vx*a.vx+a.vy*a.vy+a.vz*a.vz)
  if spd>24 then local k=24/spd;a.vx,a.vy,a.vz=a.vx*k,a.vy*k,a.vz*k end
  local wspd=math.sqrt(a.wx*a.wx+a.wy*a.wy+a.wz*a.wz)
  local maxW=a.isPole and 1.75 or 10
  if wspd>maxW then local k=maxW/wspd;a.wx,a.wy,a.wz=a.wx*k,a.wy*k,a.wz*k end
  -- Ensure a nearly-upright broken trunk starts tipping naturally in impact direction
  if wspd<.45 and a.b22>.25 then
    local tip=a.isPole and .65 or 1.1
    a.wx=a.wx-a.dy*tip
    a.wy=a.wy+a.dx*tip
  end
  a.bounced=false
  a.freeAge=0
end

local function stepVisuals(s,tiles,p,dt)
  local active=0
  local fx=s.effects
  for j=#fx,1,-1 do
    local a=fx[j]
    local remove=false
    if not live(a,tiles) then
      releaseNativeMesh(s,a,true);Pieces.release(a);remove=true
    elseif not valid(a.tile) or (p and (a.x-p.x)^2+(a.y-p.y)^2>7225) then
      restore(s,a,tiles);remove=true
    elseif a.body and a.body.view~=a then
      a.body=nil
      if not a.down and a.b22>.08 then
        beginFreeFall6DOF(a)
      else
        a.down=true;settleNative(s,a)
      end
    elseif a.free6 and not a.down then
      local remain=dt
      local effH=math.max(2.2,math.min(20,a.height or 8))
      local bx,by,bz=a.bx,a.by,a.bz
      local vx,vy,vz=a.vx,a.vy,a.vz
      local wx,wy,wz=a.wx,a.wy,a.wz
      local gz=a.groundZ
      a.freeAge=(a.freeAge or 0)+dt
      while remain>0 do
        local step=math.min(remain,.008)
        local onGround=bz<=gz+.05
        local linDamp=math.exp(-step*(onGround and 4.0 or .30))
        vx,vy=vx*linDamp,vy*linDamp
        vz=vz-9.81*step
        bx=bx+vx*step;by=by+vy*step;bz=bz+vz*step
        if bz<=gz then
          bz=gz
          if vz<-1.2 then vz=-vz*.18 else vz=0 end
        end
        -- Physically scaled slender-rod gravity topple torque tau = (1.5*g / effH) * (Z x down); tall poles tip slower under higher rotational inertia
        local kT=(a.isPole and 8.5 or 14.715)/effH
        local angDamp=math.exp(-step*(a.b22<.12 and 4.5 or .30))
        wx=(wx-a.b12*kT*step)*angDamp
        wy=(wy+a.b02*kT*step)*angDamp
        wz=wz*math.exp(-step*1.8)
        rotateBody6DOF(a,wx,wy,wz,step)
        -- Smooth ground-plane arrest (zero sudden angle snap!)
        if a.b22<=.05 then
          if not a.bounced and (wx*wx+wy*wy)>.6 then
            wx,wy=-wx*.20,-wy*.20
            a.bounced=true
          elseif a.b22<.02 then
            -- Soft restoring angular impulse toward horizontal plane
            local pen=.02-a.b22
            local lat=math.sqrt(a.b02*a.b02+a.b12*a.b12)
            if lat>1e-5 then
              local tx,ty=-a.b12/lat,a.b02/lat
              local corr=math.min(12,pen*45)*step
              wx=wx-tx*corr
              wy=wy-ty*corr
            end
            local dmp=math.exp(-step*12)
            wx,wy,wz=wx*dmp,wy*dmp,wz*dmp
          end
        end
        remain=remain-step
      end
      a.bx,a.by,a.bz=bx,by,bz
      a.vx,a.vy,a.vz=vx,vy,vz
      a.wx,a.wy,a.wz=wx,wy,wz
      a.x,a.y=bx,by
      applyPose(s,a,false)
      if (a.b22<=.08 and bz<=gz+.05 and (vx*vx+vy*vy+vz*vz)<.10 and (wx*wx+wy*wy+wz*wz)<.10) or a.freeAge>5.5 then
        a.down=true
        settleNative(s,a)
      else
        active=active+1
      end
    elseif a.omega and not a.down and not a.body then
      -- Overflow trunks (simultaneous multi-tree hit)
      local remain=dt
      local effH=math.max(2.0,a.inertiaHeight or a.height)
      while remain>0 and a.theta<1.545 do
        local step=math.min(remain,.010)
        a.omega=a.omega+step*(14.715*math.sin(math.max(.1,a.theta))/effH-.22*a.omega)
        a.theta=a.theta+step*a.omega
        remain=remain-step
      end
      if a.theta>=1.545 then a.theta=1.545;a.down=true end
      setBodyTilt(a,a.dx,a.dy,a.theta)
      if Sim and not a.splintered then
        emitImpactFX(s,a,a.bx,a.by,a.bz,a.b02,a.b12,a.b22,a.dx,a.dy)
      end
      if not applyPose(s,a,false) then error('Lost overflow tree') end
      if a.down then settleNative(s,a) else active=active+1 end
    elseif not a.down and not a.body then
      -- Signs & small props: smooth native-Hz animation
      a.age=a.age+dt
      local u=math.min(1,a.age/a.duration)
      local angle
      if a.bend then
        angle=.96*math.sin(u*math.pi)*(1-u*.55)
      else
        local f=math.min(1,u/.82)
        angle=1.535*(.45*f+.55*f*f)
        if u>.82 then angle=angle-.105*math.sin((u-.82)*math.pi/.18) end
      end
      if u==1 and a.bend then angle=0 end
      setBodyTilt(a,a.dx,a.dy,angle)
      local ok,updated=pcall(applyPose,s,a,angle==0)
      if not ok or not updated then
        for _,e in ipairs(fx) do restore(s,e,tiles) end
        s.effects={};s.visualOnly=true
        warn('Item movement unavailable, keeping soft collisions: '..tostring(updated))
        return 0
      end
      if u>=1 then a.down=true;settleNative(s,a) else active=active+1 end
    elseif a.bend and p and (a.x-p.x)^2+(a.y-p.y)^2>64 then
      remove=true
    end
    if remove then table.remove(fx,j) end
  end
  return active
end

-- Swept rectangle vs trunk/fence collision
local function axis(a,d,r,lo,hi)
  if math.abs(d)<.0001 then
    if math.abs(a)<=r then return lo,hi end
    return nil
  end
  local x,y=(-r-a)/d,(r-a)/d
  lo=math.max(lo,math.min(x,y));hi=math.min(hi,math.max(x,y))
  if lo<=hi then return lo,hi end
end

local function crossed(o,p,q)
  if q.z>p.z+p.up or q.z+q.h<p.z-p.up then return false end
  local rx,ry=o.x-q.x,o.y-q.y
  local dx,dy=p.x-o.x,p.y-o.y
  local lo,hi=axis(rx*p.fx+ry*p.fy,dx*p.fx+dy*p.fy,p.length+q.radius,0,1)
  if not lo then return false end
  return axis(rx*p.fy-ry*p.fx,dx*p.fy-dy*p.fx,p.width+q.radius,lo,hi)~=nil
end

-- Oriented panel-segment intersection for fences (2.0m - 5.4m along local +X axis!)
local function crossedFence(o,p,q)
  if q.z>p.z+p.up or q.z+q.h<p.z-p.up then return false end
  local it=q.tile.made[q.i]
  if not it or not it.getTransform then return false end
  local m=it:getTransform()
  local c0=matCol(m,0)
  local fx,fy=c0.x,c0.y
  local fn=math.sqrt(fx*fx+fy*fy)
  if fn<.01 then return crossed(o,p,q) end
  fx,fy=fx/fn,fy/fn
  -- Sample 3 points along the panel (origin, mid, end — covers both centered & end-origin panels)
  local half=q.fenceHalf or 1.2
  local sc=it.getScale and it:getScale() or 1
  local span=half*sc
  for k=-1,1 do
    local sx,sy=q.x+fx*span*k*.85,q.y+fy*span*k*.85
    local rx,ry=o.x-sx,o.y-sy
    local dx,dy=p.x-o.x,p.y-o.y
    local r=math.max(.35,span*.45)
    local lo,hi=axis(rx*p.fx+ry*p.fy,dx*p.fx+dy*p.fy,p.length+r,0,1)
    if lo and axis(rx*p.fy-ry*p.fx,dx*p.fy-dy*p.fx,p.width+r,lo,hi)~=nil then
      return true
    end
  end
  return false
end

local function footprint(t)
  local v=t.object
  local d=v:getDirectionVector()
  local n=math.sqrt(d.x*d.x+d.y*d.y)
  if n<.25 then return nil end
  local bb=v:getSpawnWorldOOBB()
  local h=bb:getHalfExtents()
  local c=bb:getCenter()
  if not c or not h or math.min(h.x,h.y)<.32 or math.max(h.x,h.y)>13 then return end
  return {x=c.x,y=c.y,z=c.z,fx=d.x/n,fy=d.y/n,length=math.max(h.x,h.y),
    width=math.min(h.x,h.y),up=math.min(h.z+.2,3.5),id=t.id}
end

-- 1.4.7 P13 Bash Bar Foundry: the fitted bar decides how well you break through the world.
-- timber 0-1 per bar (tdu/bash_bars.lua): >0 keeps lost speed through trees/poles, >=.75 splits heavy trunks,
-- >=.80 fells 20 m+ giants (>=.95 from 52 km/h). Front bar counts when moving forward, rear bar when reversing.
local barCat=nil
local function barDefs(s)
  if barCat==nil then local ok,b=false,nil;barCat=ok and type(b)=='table' and b or false end
  if not barCat then return nil,nil end
  return barCat.FRONT[s.frontBarStage or 0],barCat.REAR[s.rearBarStage or 0]
end
local function activeTimberBonus(s,t,p)
  if not Sim or not t then return 0 end
  if s.clock>=(s.barPollAt or 0) then
    s.barPollAt=s.clock+.25
    local tm=nil or (type(extensions)=='table' and nil) or nil
    local f,r=0,0
    if type(tm)=='table' then
      if type(tm.activeBashBarStage)=='function' then local ok,v=pcall(tm.activeBashBarStage);if ok then f=tonumber(v) or 0 end end
      if type(tm.activeRearBarStage)=='function' then local ok,v=pcall(tm.activeRearBarStage);if ok then r=tonumber(v) or 0 end end
    end
    s.frontBarStage,s.rearBarStage=f,r
  end
  local fd,rd=barDefs(s)
  local fwd=t.velocity.x*p.fx+t.velocity.y*p.fy
  local d=(fwd>=0) and fd or rd
  s.barNow=d
  return d and tonumber(d.timber) or 0
end

-- P13 demolition pay: count fresh tree / prop breaks and report them in small batches to tdu_main.onEnvSmash.
local function tickDemolition(s,dt)
  local trees,props=s.hits or 0,s.propHits or 0
  local lt,lp=s.demoLastTrees,s.demoLastProps
  s.demoLastTrees,s.demoLastProps=trees,props
  if lt==nil or not s.barNow then s.demoPend=nil;return end
  local d=s.barNow
  if (tonumber(d.demoTree) or 0)<=0 and (tonumber(d.demoProp) or 0)<=0 then s.demoPend=nil;return end
  local q=s.demoPend or {trees=0,props=0,at=s.clock+.6,rt=d.demoTree,rp=d.demoProp}
  q.trees=q.trees+math.max(0,trees-lt);q.props=q.props+math.max(0,props-lp)
  q.rt,q.rp=math.max(q.rt,d.demoTree),math.max(q.rp,d.demoProp)
  s.demoPend=q
  if s.clock<q.at then return end
  s.demoPend=nil
  if q.trees+q.props<=0 then return end
  local tm=nil or (type(extensions)=='table' and nil) or nil
  if type(tm)~='table' or type(tm.onEnvSmash)~='function' then return end
  local ok,paid=pcall(tm.onEnvSmash,{trees=q.trees,props=q.props,rateTree=q.rt,rateProp=q.rp})
  paid=ok and math.floor(tonumber(paid) or 0) or 0
  if paid>0 and type(ui_message)=='function' then
    pcall(ui_message,'DEMOLITION  x'..tostring(q.trees+q.props)..'   +$'..tostring(paid),2.2,'tduDemolition')
  end
end

-- Timber Harvester / Apocalypse Dozer: cleave even 20m+ giant trees at speed!
local function onGiantCleave(s,q,t,p,impactSpeed,timber)
  local tile,i=q.tile,q.i
  if not tile or not tile.forestId or tile.solid[i] then return end
  local it=tile.made[i]
  if not it or not it.getTransform then return end
  local fx=s.effects
  for j=1,#fx do if fx[j].it==it then return end end
  local vx,vy=t.velocity.x,t.velocity.y
  local spd=math.sqrt(vx*vx+vy*vy)
  local dx,dy=p.fx,p.fy
  if spd>1 then dx,dy=vx/spd,vy/spd end
  local base=it:getPosition()
  local home=it:getTransform()*MatrixF(true)
  local ah=q.actualH or q.h
  local a={
    tile=tile,i=i,forest=tile.forestId,it=it,home=home,
    x=base.x,y=base.y,bx=base.x,by=base.y,bz=base.z,
    vx=dx*math.min(10,impactSpeed*.35),vy=dy*math.min(10,impactSpeed*.35),vz=.65,
    wx=-dy*(.75+impactSpeed*.025),wy=dx*(.75+impactSpeed*.025),wz=(math.sin(i*1.9)>=0 and .25 or -.25),
    down=false,physical=true,dx=dx,dy=dy,
    isTree=true,isPole=false,isFence=false,
    height=ah,group=q.group,shape=q.shape,
    hitSpeed=impactSpeed,trunkRadius=.52
  }
  cacheHome(a)
  beginFreeFall6DOF(a)
  a.vx=dx*math.min(10,impactSpeed*.35);a.vy=dy*math.min(10,impactSpeed*.35);a.vz=.65
  a.wx=-dy*(.75+impactSpeed*.025);a.wy=dx*(.75+impactSpeed*.025)
  emitImpactFX(s,a,base.x,base.y,base.z,0,0,1,dx,dy)
  fx[#fx+1]=a
  s.hits=s.hits+1
  -- Realistic heavy resistance even for the Timber Harvester (never accelerates the car!)
  local dragK=math.min(.55,timber>=.95 and .32 or .42)
  if type(t.object.applyClusterVelocityScaleAdd)=='function' and spd>1 then
    pcall(function()
      local id=t.object:getRefNodeId()
      if id then t.object:applyClusterVelocityScaleAdd(id,1,-vx*dragK,-vy*dragK,0) end
    end)
  end
  if type(ui_message)=='function' then
    pcall(ui_message,'TIMBER CLEAVED! (Giant tree felled)',2.2,'tduTimber')
  end
end

local function smashFurniture(s,tiles,q,dx,dy,speed)
  local t,i=q.tile,q.i
  if tiles[t.id]~=t or not s.tiles[t] or not valid(t) or not t.forestId or t.solid[i] then return 0 end
  local it=t.made[i]
  if not it or not it.getTransform then return 0 end
  local fx=s.effects
  for j=1,#fx do if fx[j].it==it then return 0 end end
  local base=it:getPosition()
  local home=it:getTransform()*MatrixF(true)
  local isShelter=q.shelter==true
  local isHydrant=q.hydrant==true
  local kick=isShelter and math.min(14,speed*.55) or isHydrant and math.min(20,speed*.85) or math.min(18,speed*.72)
  local side=(math.sin(i*2.17)>=0 and 1 or -1)
  local sideK=isShelter and 1.6 or 2.8
  local liftK=isShelter and (1.2+math.min(2.8,speed*.10)) or isHydrant and (2.8+math.min(5.2,speed*.22)) or (1.8+math.min(4.0,speed*.16))
  local spinK=isShelter and (1.8+speed*.08) or (3.6+speed*.18)
  local a={
    tile=t,i=i,forest=t.forestId,it=it,home=home,
    x=base.x,y=base.y,bx=base.x,by=base.y,bz=base.z,
    vx=dx*kick-dy*side*sideK,vy=dy*kick+dx*side*sideK,vz=liftK,
    wx=-dy*spinK,wy=dx*spinK,wz=side*(isShelter and 1.5 or 3.2),
    down=false,physical=true,dx=dx,dy=dy,
    isTree=false,isPole=false,isFence=false,isFurn=true,isShelter=isShelter,isHydrant=isHydrant,
    height=q.actualH or q.h,group=q.group,shape=q.shape,
    hitSpeed=speed,trunkRadius=isShelter and .38 or .16
  }
  cacheHome(a)
  beginFreeFall6DOF(a)
  a.vx=dx*kick-dy*side*sideK;a.vy=dy*kick+dx*side*sideK;a.vz=liftK
  a.wx=-dy*spinK;a.wy=dx*spinK;a.wz=side*(isShelter and 1.5 or 3.2)
  emitImpactFX(s,a,base.x,base.y,base.z,0,0,1,dx,dy)
  fx[#fx+1]=a
  s.propHits=s.propHits+1
  return isShelter and math.min(speed*.14,2.8) or isHydrant and math.min(speed*.08,1.5) or math.min(speed*.06,1.1)
end

local function smashFence(s,tiles,q,dx,dy,speed)
  local t,i=q.tile,q.i
  if tiles[t.id]~=t or not s.tiles[t] or not valid(t) or not t.forestId or t.solid[i] then return 0 end
  local it=t.made[i]
  if not it or not it.getTransform then return 0 end
  local fx=s.effects
  for j=1,#fx do if fx[j].it==it then return 0 end end
  local base=it:getPosition()
  local home=it:getTransform()*MatrixF(true)
  local kick=math.min(18,speed*.75)
  local side=(math.sin(i*2.17)>=0 and 1 or -1)
  local a={
    tile=t,i=i,forest=t.forestId,it=it,home=home,
    x=base.x,y=base.y,bx=base.x,by=base.y,bz=base.z,
    vx=dx*kick-dy*side*2.4,vy=dy*kick+dx*side*2.4,vz=1.6+math.min(4.2,speed*.16),
    wx=-dy*(3.2+speed*.14),wy=dx*(3.2+speed*.14),wz=side*(2.4+speed*.08),
    down=false,physical=true,dx=dx,dy=dy,
    isTree=false,isPole=false,isFence=true,
    height=q.actualH or q.h,group=q.group,shape=q.shape,
    hitSpeed=speed,trunkRadius=.12
  }
  cacheHome(a)
  beginFreeFall6DOF(a)
  a.vx=dx*kick-dy*side*2.4;a.vy=dy*kick+dx*side*2.4;a.vz=1.6+math.min(4.2,speed*.16)
  a.wx=-dy*(3.2+speed*.14);a.wy=dx*(3.2+speed*.14);a.wz=side*(2.4+speed*.08)
  emitImpactFX(s,a,base.x,base.y,base.z,0,0,1,dx,dy)
  fx[#fx+1]=a
  s.propHits=s.propHits+1
  return math.min(speed*.06,1.1) -- light fence momentum feel, never stops the car!
end

local function strike(s,tiles,q,dx,dy,speed)
  local t,i=q.tile,q.i
  if tiles[t.id]~=t or not s.tiles[t] or not valid(t) or not t.forestId or t.solid[i] then return end
  local it=t.made[i]
  if not it or not it.getTransform then return end
  local fx=s.effects
  for j=1,#fx do if fx[j].it==it then return end end
  local base=it:getPosition()
  if (base.x-q.x)^2+(base.y-q.y)^2>1 or math.abs(base.z-q.z)>1 then return end
  local threshold=q.kind=='sign' and 2.8 or 2.2
  local bend=speed<threshold
  local home=it:getTransform()*MatrixF(true)
  local a={
    tile=t,i=i,forest=t.forestId,it=it,x=q.x,y=q.y,
    bx=base.x,by=base.y,bz=base.z,home=home,dx=dx,dy=dy,bend=bend,age=0,
    duration=bend and .65 or math.max(.34,math.sqrt(q.h/9.81)*1.35/(1+speed*.018))
  }
  cacheHome(a)
  fx[#fx+1]=a
  if bend then s.bends=s.bends+1 else s.hits=s.hits+1 end
  if s.hits+s.bends<=5 then
    report(string.format('%s %s %.1fm at %.1fm/s',bend and 'Bend' or 'Fall',q.group,q.h,speed))
  end
  return bend and 0 or (q.kind=='sign' and .34 or .21)
end

local function drag(v,vx,vy,k)
  local id=v:getRefNodeId()
  if id then v:applyClusterVelocityScaleAdd(id,1,-vx*k,-vy*k,0) end
end

local function carMass(s,t)
  if s.massID==t.id and s.mass then return s.mass end
  local d=core_vehicle_manager.getVehicleData(t.id)
  local mass=0
  for _,n in pairs(d and d.vdata and d.vdata.nodes or {}) do
    mass=mass+(tonumber(n.nodeWeight) or 0)
  end
  s.massID=t.id;s.mass=mass>50 and mass or 1650
  return s.mass
end

local function extraContact(s,tiles,t,o,p,q,speed,nx,ny)
  if tiles[q.tile.id]~=q.tile or not valid(q.tile) or q.tile.solid[q.i]
    or not q.tile.forestId or Physics.covered(s,q) then return 0 end
  if q.bumpUntil and s.clock<q.bumpUntil then return 0 end
  local it=q.tile.made[q.i]
  if not it or not it.getTransform then return 0 end
  local base=it:getPosition()
  if (base.x-q.x)^2+(base.y-q.y)^2>1 or math.abs(base.z-q.z)>1 then return 0 end
  local dx,dy=q.x-o.x,q.y-o.y
  -- Allow trees clipped anywhere along the swept vehicle body (front bumper through side/rear fenders when turning).
  if dx*nx+dy*ny < -p.length then return 0 end
  local half=p.width*math.abs(nx*p.fx+ny*p.fy)+p.length*math.abs(nx*p.fy-ny*p.fx)
  local factor=math.min(1,math.max(.25,(half+q.radius-math.abs(dx*ny-dy*nx))/(.36*half+q.radius)))
  local shape=q.shape or (q.tile.madeShape and q.tile.madeShape[q.i])
  local ah=q.actualH or q.h
  local u=Physics.dimensions(ah,shape,q.group)
  if u.fixed then
    q.bumpUntil=s.clock+.28
    if speed*factor>=6.0 then
      Pieces.shock(s.pieces,q.x,q.y,q.z,ah,shape,q.group,nx,ny,speed*factor,q.i)
    end
    return speed*.985*factor
  end
  local mass=carMass(s,t)
  local hitSpd=speed*factor
  local timber=s.timberNow or 0
  -- Realistic root break threshold on overflow hits so slow bumps never topple mature 5200 kg trees!
  -- P13: Breaker-class bars (timber >= .75) lower the break threshold; any timber cuts the slowdown.
  local minBreak=u.mass>=4000 and (timber>=.75 and 7.5 or 14.5) or u.mass>=400 and (timber>=.75 and 3.0 or 5.0) or 1.4
  if hitSpd<minBreak and (mass*hitSpd)<(u.mass*(timber>=.75 and 3.2 or 6.8)) then
    q.bumpUntil=s.clock+.24
    if hitSpd>=3.0 then
      Pieces.shock(s.pieces,q.x,q.y,q.z,ah,shape,q.group,nx,ny,hitSpd,q.i)
    end
    return math.min(speed*.92,hitSpd*.94)
  end
  local loss=speed*factor*u.mass/(mass+u.mass)
  if timber>0 and (q.tree or q.pole) then loss=loss*(1-.55*timber) end
  local transferred=loss*mass/u.mass
  local h=math.max(ah*.72,u.h)
  local home=it:getTransform()*MatrixF(true)
  local side=(dx*ny-dy*nx)>=0 and -1 or 1
  local kick=math.min(12,math.max(1.8,hitSpd*(u.mass<=100 and .48 or u.mass<=600 and .35 or .22)))
  local maxSpin=q.pole and 2.8 or 5.2
  local spin=math.max(.65,math.min(maxSpin,2.4*transferred*math.min(p.up,1.1)/(h*h)+hitSpd*(q.pole and .035 or .08)))
  local a={
    tile=q.tile,i=q.i,forest=q.tile.forestId,it=it,home=home,
    x=q.x,y=q.y,bx=base.x,by=base.y,bz=base.z,
    vx=nx*kick-ny*side*1.2,vy=ny*kick+nx*side*1.2,vz=.45+math.min(2.2,hitSpd*.08),
    wx=-ny*spin,wy=nx*spin,wz=side*(.35+math.min(1.8,hitSpd*.05)),
    down=false,physical=true,dx=nx,dy=ny,
    isTree=q.tree==true,isPole=q.pole==true,isFence=false,
    height=ah,group=q.group,shape=shape,
    hitSpeed=hitSpd,inertiaHeight=h,trunkRadius=u.r
  }
  cacheHome(a)
  beginFreeFall6DOF(a)
  a.vx=nx*kick-ny*side*1.2;a.vy=ny*kick+nx*side*1.2;a.vz=.45+math.min(2.2,hitSpd*.08)
  a.wx=-ny*spin;a.wy=nx*spin;a.wz=side*(.35+math.min(1.8,hitSpd*.05))
  emitImpactFX(s,a,base.x,base.y,base.z,0,0,1,nx,ny)
  s.effects[#s.effects+1]=a
  if a.isPole then s.propHits=s.propHits+1 else s.hits=s.hits+1 end
  s.extra=(s.extra or 0)+1
  if s.extra<=6 then report(string.format('Overflow contact %s %d kg, %.2f m/s transferred from car',q.group,u.mass,loss)) end
  return loss
end

local function drive(s,tiles,t,dt,active,doVisuals)
  local o=s.last
  local ready,p=pcall(footprint,t)
  if not ready or not p then
    s.last=nil
    s.badFootprint=(s.badFootprint or 0)+dt
    if s.badFootprint>1 then M.stop() end
    return
  end
  s.badFootprint=nil
  s.lastPos=p
  -- Clamped post-impact speed recovery for Timber Harvester / Apocalypse Dozer (NEVER accelerates above pre-impact!)
  local tr=s.timberWatch
  if tr then
    if tr.id~=t.id or s.clock>tr.untilT then
      s.timberWatch=nil
    else
      local nowFwd=t.velocity.x*tr.dx+t.velocity.y*tr.dy
      local lost=tr.preFwd-nowFwd
      if lost>.45 then
        local add=math.min(8,lost*tr.ratio,math.max(0,tr.preFwd-nowFwd-.15))
        if add>.05 and type(t.object.applyClusterVelocityScaleAdd)=='function' then
          pcall(function()
            local id=t.object:getRefNodeId()
            if id then t.object:applyClusterVelocityScaleAdd(id,1,tr.dx*add,tr.dy*add,0) end
          end)
        end
        s.timberWatch=nil
      end
    end
  end
  if not s.timberRecover then
    s.timberRecover=function(st,car,dx,dy,preSpd,tb)
      st.timberWatch={id=car.id,dx=dx,dy=dy,preFwd=preSpd,ratio=math.min(.60,.58*tb),untilT=st.clock+.16}
    end
  end
  local timber=activeTimberBonus(s,t,p)
  s.timberNow=timber
  Physics.update(s,tiles,t,p,follow6DOF,onGiantShock,doVisuals,timber,onGiantCleave)
  pcall(tickDemolition,s,dt)
  s.previousSpeed=t.speed
  s.last=p
  if not o or p.id~=o.id or dt>.4 then return end
  local dx,dy=p.x-o.x,p.y-o.y
  local dist=math.sqrt(dx*dx+dy*dy)
  local vx,vy=t.velocity.x,t.velocity.y
  local speed=math.sqrt(vx*vx+vy*vy)
  if speed<.35 or dist<.002 or dist>math.min(38,speed*dt*1.9+1.5)
    or math.abs(p.z-o.z)>4 or dx*vx+dy*vy<=0 then return end
  local loss,extra=0,0
  local limit=28-p.length-p.width-dist-1
  local nearby=limit>0 and (p.x-s.scanX)^2+(p.y-s.scanY)^2<limit^2 and s.close or s.targets
  local bound=p.length+p.width+dist+4.5
  for j=1,#nearby do
    local q=nearby[j]
    if q.tree or q.pole then
      if math.abs(q.x-p.x)<=bound and math.abs(q.y-p.y)<=bound and crossed(o,p,q) then
        extra=extra+extraContact(s,tiles,t,o,p,q,math.max(1.5,speed-extra),vx/speed,vy/speed)
      end
    elseif q.fence then
      if math.abs(q.x-p.x)<=bound and math.abs(q.y-p.y)<=bound and crossedFence(o,p,q) then
        loss=loss+smashFence(s,tiles,q,vx/speed,vy/speed,speed)
      end
    elseif q.furn then
      if math.abs(q.x-p.x)<=bound and math.abs(q.y-p.y)<=bound
        and ((q.fenceHalf and q.fenceHalf>.4) and crossedFence(o,p,q) or crossed(o,p,q)) then
        loss=loss+smashFurniture(s,tiles,q,vx/speed,vy/speed,speed)
      end
    elseif not s.visualOnly and active<6 and #s.effects<64 and crossed(o,p,q) then
      local hit=strike(s,tiles,q,dx/dist,dy/dist,speed)
      if hit then active=active+1;loss=loss+hit end
    end
  end
  if (loss>0 or extra>0) and type(t.object.applyClusterVelocityScaleAdd)=='function' then
    local k=math.min(speed,extra+math.min(loss,2.4,speed*.12))/speed
    pcall(drag,t.object,vx,vy,k)
  end
end

local function clear()
  local s=state
  state=nil
  if not s then return end
  for _,bucket in pairs(s.nativePool or {}) do
    for i=1,#bucket do discardMesh(bucket[i]) end
  end
  Physics.stop(s)
  local tiles=s.T.debugTiles()
  for _,a in ipairs(s.effects) do restore(s,a,tiles) end
  Pieces.clear(s.pieces)
  local refresh=false
  for t,k in pairs(s.tiles) do
    if k.flat then detach(t,k);refresh=true end
  end
  local T=s.T
  for g,entry in pairs(s.overrides) do
    if T.NO_COLLIDE[g]==true then T.NO_COLLIDE[g]=entry.old end
    refresh=true
  end
  for _,name in pairs(s.aliases) do
    T.CATALOG[name]=nil;T.NO_COLLIDE[name]=nil;T.ONE_SPELLING[name]=nil
    T.groupOff[name]=nil;T.capsNow[name]=nil
    if T.GROUP_MAX_M then T.GROUP_MAX_M[name]=nil end
  end
  if refresh and next(tiles) then
    if T.refresh then T.refresh() end
    s.R.requestCollision()
  end
end

local retry,absent=0,0
function M.stop()
  local ok,why=pcall(clear)
  if not ok then warn(why) end
  problem=nil;retry=0;absent=0
end

function M.resetMovement()
  if state then state.last=nil;state.scan=0;state.discover=0;state.massID=nil end
end

-- =====================================================================
-- onPreRender: TRUE NATIVE-HZ VISUAL SYNC (ZERO 1-FRAME LAG!)
-- =====================================================================
function M.onPreRender(dtReal)
  local s=state
  if not s or not s.ready or problem then return end
  s.preRenderUsed=true
  s.preRenderFrames=(s.preRenderFrames or 0)+1
  local dtVis=math.min(.05,math.max(.0001,tonumber(dtReal) or .016))
  local tiles=s.T.debugTiles()
  if s.anchor~=tiles then return end
  local ok,err=pcall(function()
    Physics.syncVisuals(s,tiles,follow6DOF,dtVis)
    stepVisuals(s,tiles,s.lastPos,dtVis)
    Pieces.update(s.pieces,dtVis)
  end)
  if not ok then
    s.preRenderErrs=(s.preRenderErrs or 0)+1
    if s.preRenderErrs<=3 then warn('onPreRender: '..tostring(err)) end
  end
end

local function update(s,t,dt)
  local p=t.pos
  local tiles=s.T.debugTiles()
  s.dt=dt;s.clock=s.clock+dt
  if t.speed<=.15 then s.parkedFor=(s.parkedFor or 0)+dt else s.parkedFor=0 end
  if s.anchor~=tiles then
    if s.anchor then M.stop();return end
    s.anchor=tiles
  end
  if not s.ready then
    if t.speed>.35 then return end
    local ok,box=pcall(footprint,t)
    if not ok or not box then return end
    Physics.prime(s,p)
    s.ready=true
    report('Single-player breakable physics ready for '..tostring(t.model))
  end
  if s.discover<=s.clock then
    stream(s,tiles,p)
    s.discover=s.clock+.3
  end
  local count=0
  while s.queue[s.cursor] and count<3 do
    local a=s.queue[s.cursor]
    s.cursor=s.cursor+1
    if tiles[a.t.id]==a.t and valid(a.t) then
      prepare(s,a.t);count=count+1
      if a.d<3025 then s.scan=0 end
      if a.t.n and a.t.n>=1024 then break end
    end
  end
  settle(s)
  if s.dirty and s.clock>=s.nextRequest then
    s.dirty=false;s.nextRequest=s.clock+.35
    s.R.requestCollision({p.x-55,p.y-55,0,p.x+55,p.y+55,0})
  end
  if s.scan<=s.clock then
    targets(s,tiles,p);s.scan=s.clock+(t.speed>4 and .08 or .13)
    warmNativePool(s,t)
  end
  if s.clock>=s.reportAt then
    s.reportAt=s.clock+15
    report(string.format('Tree timing movingFrames=%d preRenderFrames=%d preErrs=%d maxTreeMs=%.2f longSimSteps=%d split=%d emitted=%d nativePool=%d',
      s.moves or 0,s.preRenderFrames or 0,s.preRenderErrs or 0,s.peakCost or 0,s.slowTicks or 0,s.pieces.count,s.pieces.emitted or 0,s.nativeCount))
    s.peakCost=0;s.moves=0;s.slowTicks=0;s.preRenderFrames=0
    report(string.format('nearby=%d solid=%d trees=%d props=%d bends=%d tiles=%s vehicle=%s active=%d pool=%d',
      s.near,s.solid,s.hits,s.propHits,s.bends,tostring(next(tiles)~=nil),tostring(t.model),s.armed or 0,#s.pool))
  end
  if not s.materialsReady then s.materialsReady=Pieces.prime(s.pieces,t.speed) end
  if s.materialsReady then
    Pieces.ensureCommon(s.pieces)
    Pieces.prepare(s.pieces,s.clock,t.speed,dt)
    if not s.announced and Pieces.ready(s.pieces) then
      s.announced=true;report('Tree fragments ready')
    end
  end
  -- If live main.lua calls onPreRender(), visuals run there in lockstep with GPU draw.
  -- Standalone benchmarks/mocks that only call tick() fall back to driving visuals here.
  local doVisuals=not s.preRenderUsed
  local active=doVisuals and stepVisuals(s,tiles,p,math.min(.12,dt)) or 0
  drive(s,tiles,t,dt,active,doVisuals)
  if doVisuals then Pieces.update(s.pieces,math.min(.06,dt)) end
end

local function tick(dt,treesEnabled,onEarth,propsEnabled)
  local net=rawget(_G,'MPCoreNetwork')
  multiplayer=type(net)=='table' and
    (type(net.isMPSession)~='function' or net.isMPSession()==true
    or type(net.isGoingMPSession)=='function' and net.isGoingMPSession()==true)
    or (not net and rawget(_G,'MPVehicleGE')~=nil)
  local treesOn=treesEnabled==true
  local propsOn=(propsEnabled==nil) and (Sim~=nil and treesOn) or (propsEnabled==true)
  local anyOn=treesOn or propsOn
  if not anyOn or not onEarth or multiplayer then
    if state or problem then M.stop() end
    return
  end
  if problem then return end
  local current=package.loaded['beamngEarth/trees']
  if state and ((current and state.T~=current) or state.treesOn~=treesOn or state.propsOn~=propsOn) then
    M.stop()
  end
  dt=tonumber(dt) or 0
  if not state then
    retry=retry-dt
    if retry>0 then return end
    retry=2
    state=connect(treesOn,propsOn)
    if not state then return end
  end
  if dt<=0 then return end
  local t=U.player()
  if not t or not t.velocity or t.model=='unicycle' or t.model=='eb_tree_prop' then
    state.last=nil
    absent=absent+dt
    if state.ready and absent>1 then M.stop() end
    return
  end
  absent=0
  update(state,t,dt)
end

function M.tick(dt,treesEnabled,onEarth,propsEnabled)
  local meter=state and state.meter
  if meter then meter:stopAndReset() end
  local ok,why=pcall(tick,dt,treesEnabled,onEarth,propsEnabled)
  if ok and state and state.ready and hptimer then
    local s=state
    if not meter then s.meter=hptimer()
    elseif s.meter==meter and s.previousSpeed and s.previousSpeed>1 then
      local cost=meter:stopAndReset()
      s.peakCost=math.max(s.peakCost or 0,cost)
      s.moves=(s.moves or 0)+1
      if dt and dt>.0334 then s.slowTicks=(s.slowTicks or 0)+1 end
    end
  end
  if not ok then
    warn(why);M.stop();problem=true
  end
end

function M.status()
  if multiplayer then return 'Breakable environment is single-player only. Multiplayer uses standard Earth collisions.' end
  if problem then return 'Compatibility check failed. Standard collisions restored.' end
  if not state then return 'Waiting for BeamNG.Earth scenery.' end
  if not state.ready then return 'Stop briefly to load breakable environment. Standard collisions are on.' end
  if state.solid>0 then return string.format('Refreshing collisions for %d nearby objects.',state.solid) end
  if not next(state.T.debugTiles()) then return 'Waiting for Earth to load scenery.' end
  local debris=state.pieces
  local label=debris.failed and 'fragment error' or Pieces.ready(debris) and
    string.format('%d splintered · %d debris groups',debris.count,debris.emitted or 0) or 'loading fragments'
  return string.format('%d knocked down · %d poles/fences · %d active · %d within 55 m · %s',
    state.hits,state.propHits,state.armed or 0,state.near,label)
end

return M
