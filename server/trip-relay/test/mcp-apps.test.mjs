import test from "node:test";
import assert from "node:assert/strict";
import { mcpRoute, toolNames } from "../src/mcp.js";
const env = { BOKKI_TALK_MCP_URL: "https://room.example/mcp", BOKKI_BYOA_MCP_URL: "https://apps.example/mcp" };
const headers = { "X-Bokki-Talk": "btm_" + crypto.randomUUID() + "." + "c".repeat(64), "X-Bokki-BYOA": "z".repeat(52) };
async function route(method, params, extra = headers, scope = "write") {
  const req = new Request("https://plan.example/mcp", { method:"POST", headers:{...extra,"Content-Type":"application/json",Authorization:"Bearer plan-test"},
    body: JSON.stringify({jsonrpc:"2.0",id:1,method,params}) });
  return (await (await mcpRoute(req,{auth:{scope},env})).json()).result;
}
test("Plan unchanged; independent Talk and BYOA credentials, read scopes, outages and revocation", async t => {
  const calls = [];
  let revoked = false;
  t.mock.method(globalThis, "fetch", async (url, opts) => {
    const room = url.href === env.BOKKI_TALK_MCP_URL;
    const body = JSON.parse(opts.body);
    calls.push([url.href,opts.headers.Authorization,opts.redirect,body.method,body.params.name]);
    if (room && revoked) return new Response(null,{status:401});
    const names = room ? ["talk_check","talk_reply","admin"] : ["encoder_status","plan_changes"];
    const result = body.method === "tools/list" ? {tools:names.map(name=>({name,inputSchema:{type:"object"},annotations:{readOnlyHint:true}}))}
      : {content:[{type:"text",text:body.params.name}]};
    return Response.json({jsonrpc:"2.0",id:body.id,result});
  });
  assert.deepEqual((await route("tools/list",{},{})).tools.map(t=>t.name),toolNames());
  assert.equal(calls.length,0);
  const list = (await route("tools/list",{})).tools.map(t=>t.name);
  assert.deepEqual(list,[...toolNames(),"talk_check","talk_reply","byoa_encoder_status","byoa_plan_changes"]);
  assert.equal((await route("tools/call",{name:"talk_reply"},headers,"read")).isError,true);
  assert.equal((await route("tools/call",{name:"talk_check"})).content[0].text,"talk_check");
  assert.equal((await route("tools/call",{name:"byoa_encoder_status"})).content[0].text,"encoder_status");
  revoked=true;
  assert.equal((await route("tools/call",{name:"talk_reply"})).isError,true);
  assert.deepEqual((await route("tools/list",{})).tools.map(t=>t.name),[...toolNames(),"byoa_encoder_status","byoa_plan_changes"]);
  for(const [url,auth,redirect,method,name] of calls){
    assert.equal(redirect,"manual");
    assert.equal(auth,"Bearer "+headers[url===env.BOKKI_TALK_MCP_URL?"X-Bokki-Talk":"X-Bokki-BYOA"]);
    if(method==="tools/call")assert.notEqual(name,"talk_reply");
  }
});
test("a Talk credential cannot be forwarded to BYOA by mislabeling the header", async t => {
  let calls = 0;
  t.mock.method(globalThis, "fetch", async () => { calls++; throw Error(); });
  const list = await route("tools/list",{},{"X-Bokki-BYOA":headers["X-Bokki-Talk"]});
  assert.deepEqual(list.tools.map(t=>t.name),toolNames());
  assert.equal(calls,0);
});
test("production Talk uses only the dedicated room binding, never the BYOA origin", async t => {
  let count = 0;
  t.mock.method(globalThis, "fetch", async () => { throw Error("unexpected public request"); });
  env.BOKKI_TALK_SERVICE = {async fetch(url,opts){
    count++;
    const {id,method} = JSON.parse(opts.body);
    assert.equal(url,env.BOKKI_TALK_MCP_URL);
    assert.equal(opts.headers.Authorization,"Bearer "+headers["X-Bokki-Talk"]);
    const result = method==="tools/list" ? {tools:[{name:"talk_reply",inputSchema:{type:"object"}}]} : {content:[{type:"text",text:"accepted"}]};
    return Response.json({jsonrpc:"2.0",id,result});
  }};
  try {
    const r=await route("tools/call",{name:"talk_reply",arguments:{seq:1,text:"check"}},{"X-Bokki-Talk":headers["X-Bokki-Talk"]});
    assert.equal(r.content[0].text,"accepted");
    assert.equal(count,2);
  } finally {delete env.BOKKI_TALK_SERVICE;}
});
