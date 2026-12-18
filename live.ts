import { homedir } from "node:os"
import { execFile } from "node:child_process"
import { promisify } from "node:util"

const run = promisify(execFile)
const helper = homedir()+"/.config/opencode/live/mac-live"
const grants = new Set<string>()
let queue = Promise.resolve()

async function confirm(action:string,input:any,call:any) {
  const {signal, sessionID}=call
  signal.throwIfAborted()
  const tree=action==="tree" && typeof sessionID==="string" && sessionID.length>0
  const front=JSON.parse((await run(helper,["front"],{signal,timeout:4000})).stdout)
  if(front.pid!==input.pid) throw Error("Focus changed. Stop and check the front app.")
  // The helper owns this check because macOS grants access to its host.
  // A visit to Settings changes focus and cancels the original action.
  await run(helper,["check",action],{signal,timeout:180000})
  signal.throwIfAborted()
  const key=JSON.stringify([sessionID,front.pid,front.app])
  if(tree && grants.has(key)) return
  const message=action==="key" ? "Press "+input.key+"?" :
    action==="click" ? "Click at "+input.x+", "+input.y+" in this window?" :
    action==="type" ? "Type "+JSON.stringify(input.text)+"?" :
    action==="press" ? "Press button "+JSON.stringify(input.label)+"?" :
    action==="screen" ? "Send a window image to the model?" :
    "Send window labels to the model?"+(tree ? "\nAllow session covers all focused windows of this app in this conversation." : "")
  const buttons=tree ? '{"Cancel","Allow once","Allow session"}' : '{"Cancel","Allow once"}'
  const script=`on run argv
    set choice to display dialog (item 1 of argv) with title "OpenCode Live" buttons ${buttons} default button "Cancel" cancel button "Cancel" giving up after 45
    if gave up of choice then error number -128
    return button returned of choice
  end run`
  const prompt=message+"\n"+front.app+" · PID "+front.pid
  const choice=await run("/usr/bin/osascript",["-e",script,prompt],{signal,timeout:48000})
    .then(r=>r.stdout.trim()).catch(()=>"Cancel")
  signal.throwIfAborted()
  if(tree && choice==="Allow session") {
    if(grants.size>=128) grants.clear()
    grants.add(key)
  } else if(choice!=="Allow once") throw Error("Declined or timed out. Stop without retrying.")
}
const pid = {type:"integer",minimum:1,description:"Target foreground process identifier"}
const axis={type:"integer",minimum:0,maximum:1000}
const actions = [
  ["click","Click the front window at normalized coordinates 0–1000 relative to mac_screen, origin top left. Center is 500,500.",{pid,x:axis,y:axis}],
  ["type","Type plain Unicode into the focused field. No newlines or Return.",{pid,text:{type:"string",minLength:1,maxLength:2000}}],
  ["key","Press a key or shortcut such as return, tab, escape, backspace, cmd+l, cmd+t, cmd+a, shift+tab or cmd+shift+z",{pid,key:{type:"string",maxLength:45}}],
  ["safari","Open an explicitly user-requested HTTPS URL in Safari using macOS link handling and Safari tab preferences",{url:{type:"string",pattern:"^https://"}}],
  ["status","Check Mac permissions and helper version without reading any desktop data",{}],
  ["front","Identify the frontmost app and PID",{}],
  ["open","Launch or focus a supported app",{app:{type:"string",enum:["Finder","Safari","Notes","TextEdit","Calculator","Chrome","Settings"]}}],
  ["tree","List focused window accessibility labels and roles",{pid}],
  ["press","Press a unique button by exact label",{pid,label:{type:"string",minLength:1,maxLength:120}}],
  ["screen","Send the front app's top window JPEG to the model",{pid}]
] as const

export default {
  id:"opencode-live",
  async setup(ctx) {
    await ctx.tool.transform(tools=>{
      for(const [action,description,properties] of actions) {
        const required = Object.keys(properties)
        tools.add({
          name:"mac_"+action, description,
          input:{type:"object",properties,required,additionalProperties:false},
          options:{codemode:false,permission:"mac_"+action},
          async execute(input,call) {
            if(call.agent!=="desktop" || call.automation) throw Error("Requires interactive desktop agent")
            const {signal}=call
            signal.throwIfAborted()
            const args=[action,...required.map(key=>String(input[key]))]
            if(["press","screen","tree","click","key","type"].includes(action)) {
              const pending=queue.then(()=>confirm(action,input,call))
              queue=pending.catch(()=>{})
              await pending
            }
            signal.throwIfAborted()
            const {stdout}=await run(homedir()+"/.config/opencode/live/mac-live",args,
              {signal,timeout:10000,encoding:"buffer",maxBuffer:16*1024*1024})
            if(action!=="screen") return {content:stdout.toString().trim()}
            if(stdout[0]!==255 || stdout[1]!==216) throw Error("No JPEG captured")
            return {content:[{type:"file",mime:"image/jpeg",uri:"data:image/jpeg;base64,"+stdout.toString("base64")}]}
          }
        })
      }
    })
  }
}
