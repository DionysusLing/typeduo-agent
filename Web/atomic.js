// The host explicitly arms one empty editor. Never put this input in a form or autosave it.
export function armAtomic(port, view, permitted) {
  const quill=!!view.root?.classList?.contains('ql-editor')
  const field=quill ? view.root : view.dom
  const id=field.id, url=location.href, initial=view.state
  const key='TypeDuo2-'+id+'-'+Array.from(crypto.getRandomValues(new Uint8Array(16)),
    x=>x.toString(16).padStart(2,'0')).join('')
  const expires=performance.now()+60000
  function vacant(){
    return performance.now()<expires && location.href===url && permitted()===true &&
      port.isConnected && !port.form && !port.disabled && !port.readOnly && port.type==='text' &&
      document.activeElement===port && field.isConnected && field.id===id &&
      document.querySelectorAll('#'+id).length===1 && field.isContentEditable &&
      !field.closest('[inert],[hidden],[aria-disabled=true],[aria-readonly=true]') && !field.textContent &&
      (quill ? view.isEnabled() && view.getLength()===1 && view.getText()==='\n' :
        !view.isDestroyed && view.editable && !view.composing && view.state===initial &&
        initial.doc.childCount===1 && initial.doc.firstChild.type.name==='paragraph' &&
        initial.doc.firstChild.content.size===0)
  }
  if(!isSecureContext || top!==window || !/^[A-Za-z][A-Za-z0-9_-]{0,63}$/.test(id) ||
     !(port instanceof HTMLInputElement) || port.id || port.value || !vacant())return null
  port.id=key
  port.setAttribute('aria-label','TypeDuo 2')
  const timer=setTimeout(clear,60000)
  function clear(){
    clearTimeout(timer)
    port.removeEventListener('input',receive)
    port.removeEventListener('blur',clear)
    window.removeEventListener('pagehide',clear)
    if(port.id===key)port.removeAttribute('id')
  }
  function receive(event){
    const value=port.value
    // WebKit clears AXValue before inserting the replacement.
    if(event.isTrusted && !value)return
    if(!event.isTrusted || port.id!==key || !value.startsWith('TD2.') || !value.endsWith('.end') ||
       value.length>100000){clear();return}
    clear()
    port.value=''
    if(!vacant())return
    let packet
    try {
      const data=Uint8Array.from(atob(value.slice(4,-4)),x=>x.charCodeAt(0))
      packet=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(data))
    } catch {return}
    const {text,marks}=packet??{}
    if(packet?.port!==key || packet.editor!==(quill?'quill-ui':'prosemirror-ui') ||
       typeof text!=='string' || !text || text.length>8192 || /[\x00-\x09\x0b-\x1f\x7f-\x9f]/.test(text) ||
       !Array.isArray(marks) || marks.length<1 || marks.length>2 ||
       !marks.every(m=>Array.isArray(m) && m.length===3 && m.every(Number.isSafeInteger)))return
    const runs=[]
    let pos=0
    for(const [start,len,style] of marks.sort((a,b)=>a[0]-b[0])){
      if(start<pos || len<=0 || start+len>text.length || ![1,2].includes(style))return
      if(start>pos)runs.push([text.slice(pos,start),0])
      pos=start+len
      runs.push([text.slice(start,pos),style])
    }
    if(pos<text.length)runs.push([text.slice(pos),0])
    if(!field.dispatchEvent(new InputEvent('beforeinput',{inputType:'insertText',data:text,
      bubbles:true,cancelable:true,composed:true})) || !vacant() || port.value)return
    if(quill){
      const ops=[]
      for(const [s,style] of runs){
        for(const insert of s.split(/(\n)/).filter(Boolean)){
          ops.push(style && insert!=='\n' ? {insert,attributes:{[style===1?'bold':'italic']:true}} : {insert})
        }
      }
      ops.push({insert:'\n'})
      view.setContents(ops,'user')
      if(document.activeElement===port)view.setSelection(text.length,0,'silent')
    }else{
      const schema=initial.schema, lines=[[]]
      for(const [s,style] of runs){
        const attrs=style ? [schema.marks[style===1?'strong':'em'].create()] : []
        s.split('\n').forEach((str,i)=>{
          if(i)lines.push([])
          if(str)lines[lines.length-1].push(schema.text(str,attrs))
        })
      }
      const blocks=lines.map(line=>schema.nodes.paragraph.createChecked(null,line))
      const tr=initial.tr.replaceWith(0,initial.doc.content.size,blocks)
      tr.setSelection(initial.selection.constructor.atEnd(tr.doc))
      if(!vacant())return
      view.dispatch(tr)
      if(document.activeElement===port)view.focus()
    }
  }
  port.addEventListener('input',receive)
  port.addEventListener('blur',clear)
  window.addEventListener('pagehide',clear)
  return clear
}
