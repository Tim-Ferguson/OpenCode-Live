import { expect, test } from "bun:test"
import { mkdtemp, mkdir, writeFile, readFile, rm } from "node:fs/promises"
import { tmpdir } from "node:os"
import { join } from "node:path"

test("check the requested permission before prompting or acting", async () => {
  const home = await mkdtemp(join(tmpdir(), "opencode-live-"))
  const dir = join(home, ".config/opencode/live")
  try {
    await mkdir(dir, { recursive:true })
    await writeFile(join(dir, "mac-live"), `#!/bin/sh
echo "$*" >> "$HOME/log"
case "$1" in
  front) echo '{"app":"Calculator","pid":123}' ;;
  check) echo "Setup dismissed" >&2; exit 1 ;;
  status) echo '{}' ;;
  *) exit 2 ;;
esac
`, { mode:0o700 })
    const script = `
      import live from "./live.ts"
      const tools = new Map()
      await live.setup({ tool: { transform: f => f({ add: t => tools.set(t.name,t) }) } })
      const call = { signal:new AbortController().signal, agent:"desktop", sessionID:"test" }
      await tools.get("mac_status").execute({},call)
      for (const action of ["tree","click","screen","press","key","type"]) {
        try {
          await tools.get("mac_"+action).execute({pid:123},call)
          throw Error("Unexpected success")
        } catch (e) { if (!e.message.includes("Setup dismissed")) throw e }
      }
    `
    const child = Bun.spawn([process.execPath, "-e", script], {
      env:{ ...process.env, HOME:home }, stderr:"pipe",
    })
    expect(await child.exited, await new Response(child.stderr).text()).toBe(0)
    expect((await readFile(join(home,"log"),"utf8")).trim().split("\n")).toEqual([
      "status", "front", "check tree", "front", "check click", "front", "check screen",
      "front", "check press", "front", "check key", "front", "check type",
    ])
  } finally {
    await rm(home, { recursive:true, force:true })
  }
})
