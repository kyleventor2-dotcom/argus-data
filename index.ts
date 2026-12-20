import "jsr:@supabase/functions-js/edge-runtime.d.ts";
const json=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
Deno.serve(async(req:Request)=>{
 if(req.method!=="POST")return json({error:"Method not allowed"},405);
 const authorization=req.headers.get("Authorization");if(!authorization?.startsWith("Bearer "))return json({error:"Authentication required"},401);
 const url=Deno.env.get("SUPABASE_URL"),anon=Deno.env.get("SUPABASE_ANON_KEY"),service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
 if(!url||!anon||!service)return json({error:"Supabase function environment is incomplete."},500);
 const userRes=await fetch(`${url}/auth/v1/user`,{headers:{apikey:anon,Authorization:authorization}});if(!userRes.ok)return json({error:"Invalid or expired session."},401);
 const user=await userRes.json();if(!user?.id)return json({error:"Authenticated user identity unavailable."},401);
 const memberRes=await fetch(`${url}/rest/v1/company_users?select=role,is_active&user_id=eq.${encodeURIComponent(user.id)}&limit=1`,{headers:{apikey:service,Authorization:`Bearer ${service}`}});
 if(!memberRes.ok)return json({error:"Could not verify company membership."},500);const rows=await memberRes.json(),member=rows?.[0];
 if(!member?.is_active||!["owner","admin"].includes(member.role))return json({error:"Only active owners and administrators may trigger scan workers."},403);
 const token=Deno.env.get("GITHUB_TOKEN"),repo=Deno.env.get("GITHUB_REPOSITORY");
 if(!token||!repo||!/^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/.test(repo))return json({error:"Set GITHUB_TOKEN and GITHUB_REPOSITORY in Supabase Function secrets."},503);
 const dispatch=await fetch(`https://api.github.com/repos/${repo}/actions/workflows/scan_worker.yml/dispatches`,{method:"POST",headers:{Authorization:`Bearer ${token}`,Accept:"application/vnd.github+json","X-GitHub-Api-Version":"2022-11-28","Content-Type":"application/json"},body:JSON.stringify({ref:"main"})});
 if(!dispatch.ok)return json({error:"GitHub workflow dispatch failed.",status:dispatch.status,detail:(await dispatch.text()).slice(0,1000)},502);
 return json({workflow_run_url:`https://github.com/${repo}/actions/workflows/scan_worker.yml`,message:"Scan worker workflow dispatched. Open the workflow page to follow the run."});
});
