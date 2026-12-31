import {armAtomic} from '../../Web/atomic.js'
let changes=0
function arm(view,mode,model){
  const field=document.querySelector('.ql-editor,.ProseMirror')
  field.id='draft'
  if(!['ok','atomic','strip','stale','drop'].includes(mode)||model)return
  const port=document.createElement('input')
  port.autocomplete='off'
  document.body.append(port)
  port.focus()
  armAtomic(port,view,()=>true)
}
import {EditorState} from 'prosemirror-state'
import {EditorView} from 'prosemirror-view'
import {schema} from 'prosemirror-schema-basic'
import {exampleSetup} from 'prosemirror-example-setup'

const el=document.querySelector('#body'), badge=document.querySelector('output')
let timer
function save(model) {
  changes++
  clearTimeout(timer)
  badge.textContent='保存中'
  timer=setTimeout(async()=>{
    const res=await fetch(location.pathname,{method:'POST',headers:{'X-Changes':String(changes)},body:JSON.stringify(model)})
    badge.textContent=res.ok ? '已保存' : '未保存'
  },300)
}
async function start(){
  const {engine,model,mode}=await (await fetch(location.pathname+'/data',{cache:'no-store'})).json()
  if(mode==='unknown'){
    el.innerHTML='<div contenteditable="true" role="textbox" aria-multiline="true"><p><br></p></div>'
    return
  }
  if(engine==='q'){
    const view=new Quill(el,{modules:{toolbar:false},theme:'snow'})
    if(model)view.setContents(model)
    if(mode==='filled')view.setText('保留原稿')
    view.on('text-change',()=>save(view.getContents().ops))
    arm(view,mode,model)
  }else{
    const state=EditorState.create({schema,doc:model?schema.nodeFromJSON(model):undefined,plugins:exampleSetup({schema,menuBar:false})})
    const view=new EditorView(el,{state,dispatchTransaction(tr){
      this.updateState(this.state.apply(tr))
      if(tr.docChanged)save(this.state.doc.toJSON())
    }})
    arm(view,mode,model)
  }
  if(mode==='double')new Quill(document.querySelector('#second'),{modules:{toolbar:false},theme:'snow'})
  if(mode==='conflict')document.querySelector('.ql-editor').classList.add('ProseMirror')
}
start()
