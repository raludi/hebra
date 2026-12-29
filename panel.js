'use strict';
const $ = id => document.getElementById(id);
const labels = {lesson:'Lección', decision:'Decisión', project:'Proyecto', session:'Sesión',
  todo:'Tarea', pattern:'Patrón', reference:'Referencia', note:'Nota', prd:'Requisitos'};
const listFrame='M5 4h14q2 0 2 2v12q0 2-2 2H5q-2 0-2-2V6q0-2 2-2z M9 4v16';
const icons = {
  hideList:listFrame+' M16.5 9l-3 3 3 3',
  showList:listFrame+' M13.5 9l3 3-3 3',
  search:'M17 17l4 4 M18 10.5A7.5 7.5 0 1 1 3 10.5a7.5 7.5 0 1 1 15 0',
  all:'M3 4h7v7H3z M14 4h7v7h-7z M3 15h7v6H3z M14 15h7v6h-7z',
  sun:'M17 12a5 5 0 1 1-10 0 5 5 0 1 1 10 0 M12 2v2m0 16v2M2 12h2m16 0h2M5 5l1 1m12 12 1 1M5 19l1-1M18 6l1-1',
  moon:'M20 15A9 9 0 0 1 9 3a9 9 0 1 0 11 12',
  folder:'M3 6q0-2 2-2h5l2 3h7q2 0 2 2v9q0 2-2 2H5q-2 0-2-2z',
  tag:'M3 4v7l10 10 8-8L11 3H4a1 1 0 0 0-1 1z M8 8h.1',
  project:'M3 7h18v13H3z M9 7V4h6v3 M3 12h18 M11 12v2h2v-2',
  note:'M5 3h10l4 4v14H5z M9 11h6m-6 4h4',
  edit:'M13.5 6.5l4 4M4 20l5-1 11-11a2.83 2.83 0 0 0-4-4L5 15z',
  copy:'M9 9h12v12H9z M5 15H3V3h12v2',
  warn:'M12 3 2 21h20z M12 10v4m0 3v.2',
  check:'m4 12 5 5L20 6',
};
function el(tag, text, cls) {
  const node=document.createElement(tag);
  if(text!=null) node.textContent=text;
  if(cls) node.className=cls;
  return node;
}
function icon(name) {
  const svg=document.createElementNS('http://www.w3.org/2000/svg','svg');
  const path=document.createElementNS(svg.namespaceURI,'path');
  svg.setAttribute('viewBox','0 0 24 24');
  svg.setAttribute('aria-hidden','true');
  path.setAttribute('d',Object.hasOwn(icons,name)?icons[name]:icons.note);
  svg.append(path);
  return svg;
}
document.querySelectorAll('[data-icon]').forEach(i=>i.replaceWith(icon(i.dataset.icon)));
const states={active:'Activas',archived:'Archivadas',done:'Completadas',draft:'Borradores',proposed:'Propuestas'};
const state={folder:'',tag:'',project:'',active:'',status:'',q:'',notes:[],items:[],
  folders:[],tags:[],limit:40,more:false,showTags:false,tagQuery:''};
const filters=['q','project','folder','tag','status','active'];
const label=(map,k)=>Object.hasOwn(map,k)?map[k]:k;
let listID=0, readID=0, linksTimer, copyTimer, currentPath='';
let lookup=Promise.resolve();
const native=window.webkit?.messageHandlers?.hebra;
const reader=window.webkit?.messageHandlers?.reader;
const editor=window.webkit?.messageHandlers?.edit;
const noteMenu=window.webkit?.messageHandlers?.noteMenu;
const pane=$('reading');
let editing=false, dirty=false, editPending=false, refreshPending=false;

let listPosition;
function setNoteListVisible(visible) {
  const list=$('noteList'),rows=$('rows'),button=$('toggleList');
  if(reader||button.getAttribute('aria-expanded')===String(visible)) return;
  const progress=pane.scrollTop/Math.max(1,pane.scrollHeight-pane.clientHeight);
  if(!visible) {
    listPosition={top:rows.scrollTop,active:state.active};
    if(list.contains(document.activeElement)) pane.focus({preventScroll:true});
  }
  list.hidden=!visible;
  button.setAttribute('aria-expanded',visible);
  const label=visible?'Ocultar lista de notas':'Mostrar lista de notas';
  button.setAttribute('aria-label',label);
  button.title=label+' (⌘B)';
  button.replaceChildren(icon(visible?'hideList':'showList'));
  if(progress) pane.scrollTop=progress*(pane.scrollHeight-pane.clientHeight);
  if(visible&&listPosition) {
    if(listPosition.active===state.active) rows.scrollTop=listPosition.top;
    else rows.querySelector('[aria-current=true]')?.scrollIntoView({block:'nearest'});
  }
}
function toggleNoteList() {
  setNoteListVisible($('noteList').hidden);
  if(editing) editor.postMessage({action:'focus'}).catch(()=>{});
}
function focusSearch() {
  setNoteListVisible(true);
  $('query').focus();
  $('query').select();
}
$('toggleList').onclick=toggleNoteList;
setNoteListVisible(true);

// WebKit selecciona una palabra antes de emitir contextmenu. Solo una selección
// que existía antes del clic debe conservar el menú de texto de macOS.
let preserveSelection;
function hasSelection(e) {
  const selection=getSelection();
  if(selection.isCollapsed||!pane.contains(selection.anchorNode)) return false;
  if(e.type!=='pointerdown') return true;
  return [...selection.getRangeAt(0).getClientRects()].some(r=>
    e.clientX>=r.left&&e.clientX<=r.right&&e.clientY>=r.top&&e.clientY<=r.bottom);
}
async function showNoteMenu(e) {
  const target=e.target.closest('[data-note]');
  const selected=preserveSelection??hasSelection(e);
  preserveSelection=undefined;
  if(!target&&(!pane.contains(e.target)||e.target.closest('button')||selected
    ||!currentPath||$('copy').hidden||$('copy').disabled||pane.hasAttribute('aria-busy')
    ||$('rows').hasAttribute('aria-busy'))) return;
  e.preventDefault();
  getSelection().removeAllRanges();
  const anchor=target||pane;
  const note=target?target.dataset.note:(reader?'':state.active);
  const rect=anchor.getBoundingClientRect();
  const keyboard=e.type==='keydown'||(!e.clientX&&!e.clientY);
  const x=keyboard?rect.left+20:e.clientX;
  const y=keyboard?Math.max(1,rect.top)+Math.min(24,rect.height/2):e.clientY;
  anchor.classList.add('menu-open');
  try { await noteMenu.postMessage({note,x,y}) }
  catch(error) { editNotice(error.message) }
  finally { anchor.classList.remove('menu-open') }
}

// El texto editable y la escritura permanecen en AppKit. La página solo indica
// dónde está la columna y qué fragmento de la lectura se ha pulsado.
function editorBox() {
  const {left,top,width,height}=pane.getBoundingClientRect();
  const inset=pane.querySelector('article').getBoundingClientRect().left-left;
  return [left,top,width,height,inset];
}
function caretAt(e) {
  const point=document.caretPositionFromPoint?.(e.clientX,e.clientY)
    ??document.caretRangeFromPoint?.(e.clientX,e.clientY);
  const node=point?.offsetNode??point?.startContainer;
  const offset=point?.offset??point?.startOffset;
  if(node?.nodeType!==Node.TEXT_NODE||!e.target.contains(node)) return {};
  const start=Math.max(0,offset-64);
  const fragment=node.data.slice(start,offset+64);
  const before=document.createRange();
  before.setStartBefore($('title'));
  before.setEnd(node,start);
  const occurrence=fragment?before.toString().split(fragment,4098).length-1:0;
  return {fragment,offset:offset-start,occurrence};
}
function editNotice(message='') {
  $('editNotice').textContent=message;
  $('editNotice').hidden=!message;
}
function editorChanged(value) {
  dirty=value;
  document.body.classList.toggle('dirty',dirty);
  for(const node of document.querySelectorAll('#facets>*,section>*,#trail button:not(#theme)')) node.inert=dirty;
  $('saveEdit').disabled=!dirty;
  $('editStatus').textContent=dirty?'Sin guardar':'Markdown';
  editNotice();
}
function editReminder() {
  editNotice('Guarda o cancela los cambios para continuar.');
}
async function beginEditing(caret={}) {
  if(editing||editPending||!currentPath||$('copy').hidden||$('copy').disabled
    ||$('rows').hasAttribute('aria-busy')||pane.hasAttribute('aria-busy')) return;
  editPending=true;
  editNotice();
  try {
    await editor.postMessage({action:'open',note:reader?'':state.active,box:editorBox(),
      progress:pane.scrollTop/Math.max(1,pane.scrollHeight-pane.clientHeight),...caret});
    editing=true;
    document.body.classList.add('editing');
    editorChanged(false);
  } catch(error) { editNotice(error.message) }
  finally { editPending=false }
}
async function endEditing(action) {
  if(!editing||editPending) return;
  if(action==='leave'&&dirty) {editReminder();return}
  editPending=true;
  try {
    const changed=await editor.postMessage({action});
    editing=false;
    document.body.classList.remove('editing');
    editorChanged(false);
    if(changed||refreshPending) {
      refreshPending=false;
      if(reader) await openDocument();
      else await refreshLibrary();
    }
    if(action!=='leave') pane.focus({preventScroll:true});
  } catch(error) { editNotice(error.message) }
  finally { editPending=false }
}
function toggleEditing() {
  if(editing) endEditing('leave');
  else beginEditing();
}
if(native||reader) {
  $('edit').hidden=false;
  $('copy').classList.remove('primary');
  $('edit').onclick=toggleEditing;
  $('cancelEdit').onclick=()=>endEditing('cancel');
  $('saveEdit').onclick=()=>endEditing('save');
  // Salir del modo de edición al navegar es seguro mientras el texto siga intacto.
  function navigate(e) {
    if(e.type==='pointerdown') {
      preserveSelection=undefined;
      if(e.button===2||e.ctrlKey) {preserveSelection=hasSelection(e);return}
    }
    if((!editing&&!editPending)||!e.target.closest('#facets,section,#trail button:not(#theme)')) return;
    if(dirty||editPending) {
      e.preventDefault();
      e.stopPropagation();
      if(dirty) editReminder();
    } else endEditing('leave');
  }
  for(const event of ['pointerdown','focusin','click']) document.addEventListener(event,navigate,true);
  document.addEventListener('contextmenu',showNoteMenu);
  pane.onclick=e=>{
    if(e.button||e.metaKey||e.ctrlKey||e.shiftKey||e.altKey||!getSelection().isCollapsed
      ||e.target.closest('button,img,.imageNotice')||!e.target.closest('#body,#title')) return;
    beginEditing(caretAt(e));
  };
  new ResizeObserver(()=>{
    if(editing) editor.postMessage({action:'layout',box:editorBox()}).catch(()=>{});
  }).observe(pane);
}
// WebKit limita los cambios de historial. Agrupar solo la URL permite buscar en cada tecla.
let historyTimer, pendingHash='';
function writeHash(hash,push=false) {
  if(location.hash===hash) return;
  try { history[push?'pushState':'replaceState'](null,'',hash) }
  catch { /* La lectura sigue disponible aunque WebKit limite el historial. */ }
}
function flushHash() {
  clearTimeout(historyTimer);
  if(pendingHash) writeHash(pendingHash);
  pendingHash='';
}
function save(push=false) {
  const params=new URLSearchParams();
  for(const key of filters) if(state[key]) params.set(key,state[key]);
  if(push) {
    flushHash();
    writeHash('#'+params,true);
  } else {
    pendingHash='#'+params;
    clearTimeout(historyTimer);
    historyTimer=setTimeout(flushHash,400);
  }
}
function restore() {
  clearTimeout(historyTimer);
  pendingHash='';
  const p=new URLSearchParams(location.hash.slice(1));
  for (const key of filters) state[key]=p.get(key)||'';
  state.tag=tagKey(state.tag);
  $('query').value=state.q;
  refresh();
}
function filter(key,value) {
  setNoteListVisible(true);
  if(!key||key==='tag') {
    state.tagQuery='';
    state.showTags=false;
  }
  if(key) state[key]=state[key]===value?'':value;
  else {
    state.q=state.folder=state.tag=state.project=state.status=$('query').value='';
  }
  state.active='';
  save(true);
  refresh();
}
function folderOf(n) {
  const slash=n.path.lastIndexOf('/');
  return slash<0?'.':n.path.slice(0,slash);
}
function folderName(path) { return path==='.'?'Raíz':path.split('/').pop() }
const alphabetical=new Intl.Collator('es',{numeric:true});
function byFolder(a,b) {
  const left=a.split('/'),right=b.split('/');
  for(let i=0;i<Math.min(left.length,right.length);i++) {
    if(left[i]!==right[i]) return alphabetical.compare(left[i],right[i])||(left[i]<right[i]?-1:1);
  }
  return left.length-right.length;
}
function tagKey(tag) { return tag.normalize('NFC').toLowerCase() }
function noteTags(n) {
  return new Map((n.tags||[]).map(t=>[tagKey(t),t]));
}
function catalog(folders) {
  state.folders=folders.sort(byFolder);
  if(state.notes.some(n=>folderOf(n)==='.')) state.folders.unshift('.');
  const counts=new Map();
  for(const n of state.notes) {
    for(const [key,name] of noteTags(n)) {
      if(!counts.has(key)) counts.set(key,{key,name,count:0});
      counts.get(key).count++;
    }
  }
  state.tags=[...counts.values()].sort((a,b)=>b.count-a.count||alphabetical.compare(a.key,b.key));
  if(!state.folders.includes(state.folder)) state.folder='';
  if(!counts.has(state.tag)) state.tag='';
}
function matches(n) {
  return (!state.folder||folderOf(n)===state.folder||n.path.startsWith(state.folder+'/'))&&
    (!state.tag||n.tags.some(t=>tagKey(t)===state.tag))&&
    (!state.project||n.project===state.project)&&(!state.status||n.status===state.status);
}
function choice(key,value,name,symbol) {
  const b=el('button');
  b.append(icon(symbol),el('span',name,'ell'));
  b.setAttribute('aria-pressed',key?state[key]===value:!state.project&&!state.folder&&!state.tag&&!state.status&&!state.q);
  b.title=key==='folder'&&value!=='.'?value:name;
  b.setAttribute('aria-label',b.title);
  b.dataset.key=key+value;
  b.onclick=()=>filter(key,value);
  return b;
}
function drawTags(box) {
  const needle=tagKey(state.tagQuery.trim().replace(/^#/,''));
  const tags=state.tags.filter(({key},i)=>state.showTags?key.includes(needle):i<6||key===state.tag);
  box.replaceChildren(...tags.map(({key,name})=>choice('tag',key,name,'tag')));
  if(!tags.length) box.append(el('p','Sin etiquetas coincidentes','no-tags'));
}
function drawFacets() {
  const box=$('facets');
  const focus=box.contains(document.activeElement)?document.activeElement.dataset.key:null;
  const scroll=box.scrollTop;
  const projects=[...new Set(state.notes.map(n=>n.project).filter(Boolean))].sort();
  const nodes=[choice('','','Todas las notas','all')];
  function more(key,name) {
    const b=el('button',state[key]?'Ver menos':'Ver más','muted');
    b.dataset.key=key;
    b.setAttribute('aria-label',b.textContent+' '+name);
    b.setAttribute('aria-expanded',state[key]);
    b.onclick=()=>{
      state[key]=!state[key];
      state.tagQuery='';
      drawFacets();
      if(key==='showTags'&&state[key]) $('tagSearch')?.focus();
    };
    nodes.push(b);
  }
  if(state.folders.length) nodes.push(el('h2','Carpetas'));
  for(const path of state.folders) {
    const b=choice('folder',path,folderName(path),'folder');
    const depth=path.split('/').length-1;
    if(depth) b.style.paddingInlineStart=8+Math.min(depth,5)*13+'px';
    nodes.push(b);
  }
  if(state.tags.length) {
    nodes.push(el('h2','Etiquetas'));
    const tags=el('div');
    if(state.showTags&&state.tags.length>6) {
      const field=el('input');
      field.type='search';
      field.id='tagSearch';
      field.placeholder='Filtrar etiquetas';
      field.setAttribute('aria-label',field.placeholder);
      field.value=state.tagQuery;
      field.oninput=()=>{state.tagQuery=field.value;drawTags(tags)};
      nodes.push(field);
    }
    drawTags(tags);
    nodes.push(tags);
    if(state.tags.length>6) more('showTags','etiquetas');
  }
  if(projects.length) nodes.push(el('h2','Proyectos'));
  for(const [i,p] of projects.entries()) if(state.more||i<8||state.project===p)
    nodes.push(choice('project',p,p,'project'));
  if(projects.length>8) more('more','proyectos');
  box.replaceChildren(...nodes);
  if(focus!=null) [...box.querySelectorAll('button')].find(n=>n.dataset.key===focus)?.focus({preventScroll:true});
  if(scroll) box.scrollTop=scroll;
  const choices=new Set([...state.notes.map(n=>n.status),state.status]);
  choices.delete('');
  $('status').replaceChildren(new Option('Estado',''),...[...choices].map(s=>new Option(label(states,s),s)));
  $('status').value=state.status;
}
const formatDate=new Intl.DateTimeFormat('es',{day:'numeric',month:'short',year:'numeric'});
function date(value) {
  if(!/^\d{4}-\d{2}-\d{2}$/.test(value)) return '';
  const d=new Date(value+'T12:00:00');
  return isNaN(d)?'':formatDate.format(d);
}
function drawRows() {
  $('total').textContent=state.items.length;
  $('listTitle').textContent=state.q?'Resultados':'Notas';
  const rows=$('rows');
  const nodes=[];
  const selected=state.items.findIndex(n=>n.path===state.active);
  for(const [i,n] of state.items.slice(0,state.limit).entries()) {
    const b=el('button',null,'row');
    if(noteMenu) b.dataset.note=n.path;
    b.setAttribute('aria-current',n.path===state.active);
    b.tabIndex=i===Math.max(0,selected)?0:-1;
    b.title=n.title;
    const name=n.path.slice(n.path.lastIndexOf('/')+1);
    // Conserva el final para distinguir archivos que comparten prefijo.
    const tail=name.search(/[^\s._-]{0,10}\.[^.]+$/u);
    const filename=el('span',null,'filename');
    filename.title=name;
    filename.append(icon('note'),el('small',name.slice(0,tail),'ell'),name.slice(tail));
    b.onclick=()=>choose(n,true);
    const line=el('span');
    const path=folderOf(n);
    if(state.folder!==path) {
      const folder=el('small',folderName(path),'ell');
      folder.title=path==='.'?'Raíz':path;
      line.append(icon('folder'),folder);
    }
    if(n.status==='archived') line.append(el('small','Archivada'));
    if(n.stale) {
      const warn=icon('warn');
      warn.classList.add('alert');
      line.append(warn);
      b.title+=' (decisión por confirmar)';
      b.setAttribute('aria-label',b.title+' · '+name);
    }
    const when=date(n.date);
    if(when) line.append(el('time',when));
    b.append(el('strong',n.title),filename);
    if(line.childNodes.length) b.append(line);
    nodes.push(b);
  }
  if(state.limit<state.items.length) {
    const more=el('button','Ver más','more');
    more.onclick=()=>{
      const old=state.limit;
      state.limit+=40;
      drawRows();
      $('rows').children[old]?.focus();
    };
    nodes.push(more);
  }
  rows.replaceChildren(...nodes);
}
async function request(path) {
  if(native) {
    const data=JSON.parse(await native.postMessage(path));
    if(data===null) throw Error('No se pudo leer la memoria');
    return data;
  }
  const r=await fetch(path,{cache:'no-store'});
  if(!r.ok) throw Error('No se pudo leer la memoria');
  return r.json();
}
// El documento no proporciona nunca una URL al visor. La app solo devuelve
// bytes de una imagen comprobada, y una URL externa requiere un clic real.
const imageLoader=window.webkit?.messageHandlers?.image;
const pendingImages=new WeakMap();
const visibleImages=new IntersectionObserver(entries=>{
  for(const entry of entries) if(entry.isIntersecting) {
    visibleImages.unobserve(entry.target);
    pendingImages.get(entry.target)?.();
  }
},{root:pane,rootMargin:'320px'});
function imageSlot(note,source,alt='',width='',wiki=false) {
  const box=el('span',null,'imageNotice');
  const title=alt||source.split(/[?#]/)[0].split('/').pop()||'Imagen';
  const remote=/^https:\/\//i.test(source);
  const failed=()=>box.replaceChildren(el('span',title+' · Imagen no disponible'));
  async function load() {
    if(!box.isConnected) return;
    box.textContent='Cargando imagen…';
    try {
      const data=await imageLoader.postMessage({note,source,wiki,remote});
      if(!box.isConnected) return;
      if(!data?.startsWith('data:image/')) {failed();return}
      const img=el('img');
      img.alt=title;
      if(/^[1-9]\d{0,3}$/.test(width)) img.width=Number(width);
      img.onload=()=>box.replaceWith(img);
      img.onerror=failed;
      img.src=data;
    } catch {failed()}
  }
  if(!imageLoader||!source||source.length>8192) {failed();return box}
  if(remote) {
    let url;
    try {url=new URL(source)} catch {failed();return box}
    if(url.username||url.password||url.port) {failed();return box}
    source=url.href;
    const b=el('button','Cargar');
    b.title='Cargar imagen de '+url.hostname;
    b.setAttribute('aria-label',b.title);
    b.onclick=e=>{if(e.isTrusted) load()};
    box.append(el('span',title+' · '+url.hostname),b);
  } else if(/^(?:[a-z][\w+.-]*:|\/|\\)/i.test(source)) failed();
  else {
    box.textContent=title;
    pendingImages.set(box,load);
    visibleImages.observe(box);
  }
  return box;
}
function imageEmbeds(body,note) {
  const walker=document.createTreeWalker(body,NodeFilter.SHOW_TEXT);
  const parts=[];
  while(walker.nextNode()) {
    const n=walker.currentNode;
    if(/!\[\[|<img\s/i.test(n.data)&&!n.parentElement?.closest('pre,code,.imageNotice')) parts.push(n);
  }
  for(const n of parts) {
    const f=document.createDocumentFragment();
    let start=0;
    for(const m of n.data.matchAll(/!\[\[([^\[\]|\n]+\.(?:png|jpe?g|gif|webp|svg|avif|heic|heif|bmp|tiff?))(?:\|([^\]\n]*))?\]\]|<img\s[^>]{1,8192}>/gi)) {
      // El HTML original está escapado. Solo se recuperan tres valores de texto.
      const attrs={};
      if(!m[1]) for(const a of m[0].matchAll(/\s(src|alt|width)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/gi)) {
        attrs[a[1].toLowerCase()]=a[2]??a[3]??a[4];
      }
      const source=m[1]||attrs.src;
      if(!source) continue;
      const width=m[1]?m[2]?.split('x')[0]:attrs.width;
      f.append(n.data.slice(start,m.index),imageSlot(note,source.trim(),attrs.alt,width,!!m[1]));
      start=m.index+m[0].length;
    }
    if(start) {f.append(n.data.slice(start));n.replaceWith(f)}
  }
}
// Blood escapa el HTML. Solo el par de marcas de centrado delimita un bloque
// de Markdown ya filtrado. El resto del HTML sigue siendo texto.
function centerBlocks(body) {
  const open=/^\s*<div\s+align\s*=\s*(?:"center"|'center'|center)\s*>/i;
  const close=/<\/div\s*>\s*$/i;
  let start;
  for(const p of [...body.children]) {
    if(p.tagName!=='P') continue;
    if(open.test(p.firstChild?.data)) start=p;
    if(!start||!close.test(p.lastChild?.data)) continue;
    start.firstChild.data=start.firstChild.data.replace(open,'');
    p.lastChild.data=p.lastChild.data.replace(close,'');
    const box=el('div',null,'md-center');
    const end=p.nextSibling;
    start.before(box);
    while(box.nextSibling!==end) box.append(box.nextSibling);
    for(const edge of [start,p])
      if(!edge.childElementCount&&!edge.textContent.trim()) edge.remove();
    start=null;
  }
}
function documentBody(html,note='') {
  visibleImages.disconnect();
  const t=el('template');
  t.innerHTML=html;
  const tags=new Set('P DIV BR HR H1 H2 H3 H4 H5 H6 EM STRONG DEL S UL OL LI PRE CODE BLOCKQUOTE TABLE THEAD TBODY TR TD TH SUP SUB'.split(' '));
  for (const n of t.content.querySelectorAll('*')) {
    if(n.tagName==='IMG') n.replaceWith(imageSlot(note,n.getAttribute('src')||'',n.getAttribute('alt')||''));
    else if(!tags.has(n.tagName)) n.replaceWith(...n.childNodes);
    else for(const a of [...n.attributes]) n.removeAttribute(a.name);
  }
  if(/&lt;div\s/i.test(html)) centerBlocks(t.content);
  imageEmbeds(t.content,note);
  return t.content;
}
function documentTitle(body,label) {
  const first=body.firstElementChild;
  const title=$('title');
  title.textContent=first?.matches('.md-center:has(>h1)')?'':label;
  if(first?.tagName==='H1') {
    if(reader) title.replaceChildren(...first.childNodes);
    first.remove();
  }
}
function destination(target) {
  const clean=target.split('#')[0].trim().replace(/\.md$/i,'');
  if(!clean) return null;
  const matches=state.notes.filter(n=>n.path===clean+'.md'||n.path.endsWith('/'+clean+'.md'));
  return matches.find(n=>n.path===clean+'.md')||
    matches.find(n=>n.path===state.active.slice(0,state.active.lastIndexOf('/')+1)+clean+'.md')||
    (matches.length===1?matches[0]:null);
}
function link(n,text) {
  const a=el('button',text,'link');
  if(noteMenu) a.dataset.note=n.path;
  a.title=n.title;
  a.onclick=()=>{
    state.folder=state.tag=state.project=state.q=state.status=$('query').value='';
    state.active=n.path;
    save(true);
    refresh(true);
  };
  return a;
}
function wiki(body) {
  const walker=document.createTreeWalker(body,NodeFilter.SHOW_TEXT);
  const parts=[];
  while(walker.nextNode()) {
    const node=walker.currentNode;
    if(node.data.includes('[[')&&!node.parentElement?.closest('pre,code,.imageNotice')) parts.push(node);
  }
  for(const node of parts) {
    const f=document.createDocumentFragment();
    let i=0;
    for(const m of node.data.matchAll(/\[\[([^\[\]\n|]+)(?:\|([^\]\n]+))?\]\]/g)) {
      const n=destination(m[1]);
      if(!n) continue;
      f.append(node.data.slice(i,m.index),link(n,m[2]||m[1]));
      i=m.index+m[0].length;
    }
    if(i) { f.append(node.data.slice(i));node.replaceWith(f) }
  }
}
function incoming(paths) {
  const box=$('links');
  box.replaceChildren();
  const notes=paths.map(p=>state.notes.find(n=>n.path===p)).filter(Boolean);
  if(!notes.length) return;
  box.append(el('h2','Enlaces entrantes'));
  function show(offset) {
    for(const n of notes.slice(offset,offset+6)) box.append(link(n,n.title));
    if(offset+6<notes.length) {
      const more=el('button','Ver más','more');
      more.onclick=()=>{more.remove();show(offset+6);box.children[offset+7]?.focus()};
      box.append(more);
    }
  }
  show(0);
}
function empty(text) {
  editNotice();
  readID++;
  state.active=currentPath='';
  $('reading').removeAttribute('aria-busy');
  $('copy').hidden=$('warn').hidden=true;
  for(const id of ['trail','title','meta','links']) $(id).replaceChildren();
  $('body').replaceChildren(el('p',text,'empty'));
}
function copyLabel(done=false) {
  $('copy').replaceChildren(icon(done?'check':'copy'),el('span',done?'Copiada':'Copiar ruta'));
}
async function read(n,first=null) {
  editNotice();
  const id=++readID;
  clearTimeout(linksTimer);
  $('copy').disabled=$('edit').disabled=true;
  $('reading').scrollTop=0;
  $('reading').setAttribute('aria-busy','true');
  try {
    const encodedPath=encodeURIComponent(n.path);
    const data=first??await request('/read?quick=1&path='+encodedPath);
    if(id!==readID||state.active!==n.path) return;
    const body=documentBody(data.html,n.path);
    documentTitle(body,n.title);
    wiki(body);
    const project=n.project&&destination('project-'+n.project);
    const path=folderOf(n);
    const crumb=el('button',path==='.'?'Raíz':path,'ell');
    crumb.title=crumb.textContent;
    crumb.setAttribute('aria-pressed',path===state.folder);
    crumb.onclick=()=>filter('folder',path);
    $('trail').replaceChildren(icon('folder'),crumb);
    const meta=$('meta');
    meta.replaceChildren();
    if(n.kind) meta.append(el('span',label(labels,n.kind)));
    if(n.project&&n.kind!=='project') meta.append(project?link(project,n.project):el('span',n.project));
    const when=date(n.date);
    if(when) meta.append(el('time',when));
    if(n.status!=='active') $('meta').append(el('span',n.status==='archived'?'Archivada':label(states,n.status)));
    for(const [key,name] of noteTags(n)) {
      const tag=el('button','#'+name,'tag');
      tag.setAttribute('aria-pressed',state.tag===key);
      tag.onclick=()=>filter('tag',key);
      meta.append(tag);
    }
    $('warn').hidden=!n.stale;
    if(n.stale) $('warn').replaceChildren(icon('warn'),el('span','Decisión por confirmar. '+(date(n.confirmed)?'Última revisión el '+date(n.confirmed)+'.':'Sin fecha de revisión válida.')));
    $('body').replaceChildren(body);
    $('links').replaceChildren();
    // No recorrer todas las notas por cada tecla o paso con las flechas.
    linksTimer=setTimeout(async()=>{
      if(id!==readID) return;
      try {
        const paths=await request('/incoming?path='+encodedPath);
        if(id===readID) incoming(paths);
      } catch {
        if(id===readID) $('links').textContent='No se pudieron leer los enlaces entrantes.';
      }
    },150);
    currentPath=data.path;
    $('copy').hidden=$('copy').disabled=$('edit').disabled=false;
    copyLabel();
  } catch {
    if(id===readID) empty('No se pudo abrir la nota. Vuelve a buscarla.');
  } finally { if(id===readID||!state.active) $('reading').removeAttribute('aria-busy') }
}
function choose(n,push=false) {
  state.active=n.path;
  save(push);
  for (const [i,row] of $('rows').querySelectorAll('.row').entries()) {
    const on=n.path===state.items[i].path;
    row.setAttribute('aria-current',on);
    row.tabIndex=on?0:-1;
  }
  read(n);
}
async function refresh(focus=false) {
  const id=++listID;
  readID++;
  const q=state.q.trim();
  $('rows').setAttribute('aria-busy','true');
  try {
    // Si llega otra consulta, conserva solo la última que aún no ha empezado.
    const preview=q&&!state.folder&&!state.tag&&!state.project&&!state.status&&!state.active;
    const url='/notes?catalog=1'+(q?'&q='+encodeURIComponent(q):'')+(preview?'&preview=1':'');
    const pending=lookup.then(()=>id===listID?request(url):null);
    lookup=pending.catch(()=>{});
    const response=await pending;
    if(id!==listID) return;
    const {notes:results,folders}=response;
    if(!q) {
      results.sort((a,b)=>b.date.localeCompare(a.date)||a.path.localeCompare(b.path));
      state.notes=results;
    } else {
      if(!state.notes.length) state.notes=await request('/notes');
      if(id!==listID) return;
      const changed=new Set(results.map(n=>n.path));
      state.notes=[...state.notes.filter(n=>!changed.has(n.path)),...results];
    }
    catalog(folders);
    state.items=results.filter(matches);
    const i=Math.max(0,state.items.findIndex(n=>n.path===state.active));
    const n=state.items[i];
    state.limit=Math.max(40,i+1);
    state.active=n?.path||'';
    const reading=n&&read(n,n===results[0]?response.first:null);
    $('rows').scrollTop=0;
    drawFacets();
    drawRows();
    if(n) {
      if(i) $('rows').children[i].scrollIntoView({block:'nearest'});
      await reading;
    } else if(state.folder&&!state.tag&&!state.project&&!state.status&&!q) {
      empty('Esta carpeta aún no contiene notas Markdown.');
    } else empty(state.notes.length?'Sin resultados. Prueba otra búsqueda o cambia los filtros.':'Las notas Markdown de tu carpeta aparecerán aquí.');
    if(id!==listID) return;
    if(focus) $('reading').focus();
    save();
  } catch {
    if(id===listID) empty('No se pudo leer la carpeta. Comprueba que Hebra está en marcha.');
  } finally {
    if(id===listID) $('rows').removeAttribute('aria-busy');
  }
}
async function refreshLibrary() {
  if(editing) {refreshPending=true;return}
  const {active}=state;
  const scroll=$('reading').scrollTop;
  if(state.q.trim()) state.notes=[];
  await refresh();
  if(state.active===active) $('reading').scrollTop=scroll;
}
function changeTheme(theme) {
  const dark=theme==='dark';
  document.documentElement.dataset.theme=theme;
  $('theme').replaceChildren(icon(dark?'sun':'moon'));
  $('theme').title=dark?'Modo claro':'Modo oscuro';
  $('theme').setAttribute('aria-label',$('theme').title);
}
const scheme=matchMedia('(prefers-color-scheme: dark)');
let theme;
try{theme=localStorage.getItem('theme')}catch{}
changeTheme(theme||(scheme.matches?'dark':'light'));
$('theme').onclick=()=>{
  theme=document.documentElement.dataset.theme==='dark'?'light':'dark';
  changeTheme(theme);
  if(native||reader) window.webkit.messageHandlers.theme.postMessage(theme).catch(()=>{});
  try{localStorage.setItem('theme',theme)}catch{}
};
scheme.onchange=()=>{if(!theme)changeTheme(scheme.matches?'dark':'light')};
$('copy').onclick=async()=>{
  if(!currentPath)return;
  try {
    if(native||reader) await window.webkit.messageHandlers.copyPath.postMessage(reader?'':currentPath);
    else await navigator.clipboard.writeText(currentPath);
    copyLabel(true);
  } catch {
    const field=el('input');
    field.value=currentPath;
    field.readOnly=true;
    field.setAttribute('aria-label','Ruta de la nota');
    $('trail').replaceChildren(field);
    field.select();
    return;
  }
  clearTimeout(copyTimer);
  copyTimer=setTimeout(()=>copyLabel(),1600);
};
$('status').onchange=e=>filter('status',e.target.value);
function search() {
  if(state.q===$('query').value&&$('rows').hasAttribute('aria-busy')) return;
  state.active='';
  state.q=$('query').value;
  refresh();
}
$('query').oninput=e=>{if(!e.isComposing) search()};
$('query').oncompositionend=search;
document.addEventListener('keydown',e=>{
  if(!reader&&!e.isComposing&&e.metaKey&&!e.ctrlKey&&!e.altKey&&!e.shiftKey&&e.key.toLowerCase()==='b') {
    e.preventDefault();
    toggleNoteList();
    return;
  }
  if(noteMenu&&e.shiftKey&&e.key==='F10') {showNoteMenu(e);return}
  if(editing&&e.key==='Escape'&&!e.isComposing) {e.preventDefault();endEditing('leave');return}
  if(dirty) return;
  if(reader||e.isComposing) return;
  if((e.metaKey||e.ctrlKey)&&e.key.toLowerCase()==='k') {
    e.preventDefault();
    focusSearch();
  } else if(e.target===$('query')) {
    if(e.key==='Escape'){e.preventDefault();$('query').value='';search()}
    if(e.key==='Enter'){e.preventDefault();search()}
    if(e.key==='ArrowDown'){e.preventDefault();$('rows').querySelector('[aria-current=true]')?.focus()}
  } else if(e.target.classList.contains('row')&&['ArrowDown','ArrowUp','Home','End'].includes(e.key)) {
    e.preventDefault();
    const rows=[...$('rows').querySelectorAll('.row')];
    const i=e.key==='Home'?0:e.key==='End'?rows.length-1:rows.indexOf(e.target)+(e.key==='ArrowDown'?1:-1);
    if(rows[i]) {rows[i].focus();choose(state.items[i])}
    else if(i===rows.length) $('rows').querySelector('.more')?.focus();
  }
});
async function openDocument() {
  if(!document.body.classList.contains('document')) {
    document.body.classList.add('document');
    $('trail').replaceChildren(...document.querySelector('.brand').childNodes);
  }
  $('copy').hidden=true;
  $('reading').setAttribute('aria-busy','true');
  try {
    const {name,html}=await reader.postMessage('read');
    const body=documentBody(html);
    if(!body.firstElementChild&&!body.textContent.trim())
      body.append(el('p','Este archivo está vacío.','muted'));
    documentTitle(body,name);
    $('body').replaceChildren(body);
    currentPath=name;
    $('copy').hidden=false;
    const pane=$('reading');
    pane.classList.add('initial-focus');
    pane.addEventListener('blur',()=>pane.classList.remove('initial-focus'),{once:true});
    pane.focus({preventScroll:true});
  } catch {
    currentPath='';
    $('title').replaceChildren();
    $('body').replaceChildren(el('p','No se pudo leer el archivo. Comprueba los permisos, la codificación UTF-8 y el límite de 16 MiB.','empty'));
  } finally { $('reading').removeAttribute('aria-busy') }
}
if(reader) openDocument();
else {
  window.addEventListener('popstate',restore);
  restore();
}
