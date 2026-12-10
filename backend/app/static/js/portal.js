
const $ = id => document.getElementById(id);
const view = $("view");
const readOnly = ROLE.toLowerCase().replace(/\s/g,"") === "readonly";
const superAdmin = ROLE.toLowerCase().replace(/\s/g,"") === "superadmin";
const allowed = key => NAV.some(x => x.key === key);

const E = (tag,text="",cls="") => {
    const e=document.createElement(tag);
    e.textContent=text ?? "?";
    e.className=cls;
    return e;
};

function B(text,fn,cls=""){
    const b=E("button",text,cls);
    b.type="button";
    b.onclick=async()=>{
        b.disabled=true;
        try{await fn()}
        catch(e){message(e.message,true)}
        finally{b.disabled=false}
    };
    return b;
}

function message(text,error=false){
    $("message").hidden=false;
    $("message").textContent=text;
    $("message").className=error?"error":"";
}

// AJAX coalescing; no persistent or completed report cache.
const uxPendingReads = new Map();
async function api(path,method="GET",payload=null){
    const verb=method.toUpperCase();
    const reading=verb==="GET" && payload===null;
    // Full URL includes the report period, anchor and all other query parameters.
    const key=new URL("/admin/ui/"+path,location.origin).href;
    if(reading && uxPendingReads.has(key)) return uxPendingReads.get(key);
    if(!reading) uxPendingReads.clear();
    const options={method:verb,credentials:"same-origin",cache:"no-store"};
    if(payload!==null){
        options.headers={"Content-Type":"application/json"};
        options.body=JSON.stringify(payload);
    }
    const task=(async()=>{
        const r=await fetch("/admin/ui/"+path,options);
        if(r.status===401 || r.status===403) uxPendingReads.clear();
        if(r.status===401) throw Error("Session expired. Please sign in again.");
        const d=await r.json();
        if(!r.ok) throw Error(typeof d.detail==="string"?d.detail:JSON.stringify(d.detail||d));
        return d;
    })();
    if(reading) uxPendingReads.set(key,task);
    try{return await task;}
    finally{
        if(reading){
            if(uxPendingReads.get(key)===task) uxPendingReads.delete(key);
        }else{uxPendingReads.clear();}
    }
}

const data=key=>api("data/"+key);
const val=x=>x===null||x===undefined?"?":String(x);
const formatDate=x=>x?new Date(x).toLocaleString("en-MY",{timeZone:"Asia/Kuala_Lumpur"}):"?";
const rows=x=>Array.isArray(x)?x:(x.records||x.items||[]);

function link(text,url,cls="button secondary small"){
    const a=E("a",text,cls);a.href=url;return a;
}

function heading(title,subtitle,actions=[]){
    const head=E("div","","page-heading");
    const a=E("div");
    a.append(E("h1",title),E("p",subtitle,"subtitle"));
    const b=E("div","","actions");
    b.append(...actions);head.append(a,b);view.append(head);
}

function panel(title,action=null){
    const p=E("section","","panel");
    const h=E("div","","panel-heading");
    h.append(E("h2",title));
    if(action)h.append(action);
    p.append(h);return p;
}

function status(active,a="Active",b="Inactive"){
    return E("span",active?a:b,"status"+(active?"":" off"));
}

function table(records,columns,actions=null){
    const wrap=E("div","","panel table-panel");
    const t=E("table");
    const head=E("tr");
    columns.forEach(c=>head.append(E("th",c[0])));
    if(actions)head.append(E("th","Actions"));
    const thead=E("thead");thead.append(head);t.append(thead);
    const body=E("tbody");
    records.forEach(r=>{
        const tr=E("tr");
        columns.forEach(c=>{
            const td=E("td");
            const v=typeof c[1]==="function"?c[1](r):val(r[c[1]]);
            td.append(v instanceof Node?v:document.createTextNode(v));
            tr.append(td);
        });
        if(actions){
            const td=E("td");const a=E("div","","actions");
            a.append(...actions(r));td.append(a);tr.append(td);
        }
        body.append(tr);
    });
    t.append(body);wrap.append(t);
    if(!records.length)wrap.append(E("div","No records available.","empty"));
    return wrap;
}

function toggle(checked,fn,disabled=false){
    const l=E("label","","switch");
    const i=E("input");
    i.type="checkbox";i.checked=checked;i.disabled=disabled;
    i.setAttribute("aria-label","Change permission or status");
    i.onchange=async()=>{
        i.disabled=true;
        try{await fn(i.checked)}
        catch(e){i.checked=!i.checked;message(e.message,true)}
        finally{i.disabled=disabled}
    };
    l.append(i,E("span"));return l;
}

function editor(title,fields,save){
    $("editorTitle").textContent=title;
    $("editorFields").replaceChildren();
    $("editorError").textContent="";
    fields.forEach(f=>{
        const l=E("label",f.label||f.key);
        const i=E(f.type==="textarea"?"textarea":"input");
        i.name=f.key;
        if(f.type==="checkbox"){
            i.type="checkbox";i.checked=!!f.value;
        }else{
            if(f.type!=="textarea")i.type=f.type||"text";
            i.value=f.value??"";
            i.required=true;
            if(f.type==="number"){i.min=1;i.max=30}
        }
        l.append(i);$("editorFields").append(l);
    });
    $("editorForm").onsubmit=async ev=>{
        ev.preventDefault();
        const b=$("editorForm").querySelector("[type=submit]");
        b.disabled=true;
        try{
            const payload={};
            $("editorFields").querySelectorAll("input,textarea").forEach(i=>{
                payload[i.name]=i.type==="checkbox"?i.checked:
                    i.type==="number"?Number(i.value):i.value.trim();
            });
            await save(payload);
            $("editor").close();
            message("Changes saved successfully.");
            await load();
        }catch(e){$("editorError").textContent=e.message}
        finally{b.disabled=false}
    };
    $("editor").showModal();
}

$("cancelBtn").onclick=()=>$("editor").close();

function metric(label,value,description,color){
    const p=E("div","","stat-card");
    const l=E("div","","label");
    const d=E("span","","dot");d.style.background=color;
    l.append(d,document.createTextNode(label));
    p.append(l,E("strong",val(value)),E("small",description,"muted"));
    return p;
}

function riskGraphic(target,list){
    if(!Array.isArray(list)){
        target.append(E("div","Risk report unavailable.","empty"));
        return;
    }
    const colors={Low:"#25ad72",Medium:"#eca344",High:"#dc5265",NotAssessed:"#a7afbf"};
    const total=list.filter(x=>x.name!=="NotAssessed").reduce((s,x)=>s+Number(x.count),0);
    const bar=E("div","","risk-bar");
    list.filter(x=>x.name!=="NotAssessed").forEach(r=>{
        const b=E("div");
        b.style.background=colors[r.name];
        b.style.width=total?`${r.count/total*100}%`:"0%";
        bar.append(b);
    });
    target.append(bar);
    list.forEach(r=>{
        const l=E("div","","risk-line");
        const d=E("span","","dot");d.style.background=colors[r.name];
        const percent=total&&r.name!=="NotAssessed"?` (${(r.count/total*100).toFixed(1)}%)`:"";
        l.append(d,E("span",r.name==="NotAssessed"?"Not assessed":r.name+" Risk"),
            E("strong",r.count+percent));
        target.append(l);
    });
    if(!total)target.append(E("small","No completed assessments.","muted"));
}

function chart(target,series,bar=false){
    if(!Array.isArray(series)||!series.length){
        target.append(E("div","No recorded data available.","empty"));return;
    }
    const ns="http://www.w3.org/2000/svg";
    const svg=document.createElementNS(ns,"svg");
    svg.setAttribute("viewBox","0 0 600 200");
    svg.setAttribute("class","chart");
    svg.setAttribute("role","img");
    svg.setAttribute("aria-label","Actual recorded values over time");
    const add=(tag,attrs,text)=>{
        const el=document.createElementNS(ns,tag);
        Object.entries(attrs).forEach(([k,v])=>el.setAttribute(k,v));
        if(text!==undefined)el.textContent=text;
        svg.append(el);
    };
    const maximum=Math.max(1,...series.map(x=>Number(x.count)||0));
    const step=Math.max(1,Math.ceil(maximum/4));
    const max=step*4;
    for(let i=0;i<=4;i++){
        const y=165-i*35;
        add("line",{x1:38,y1:y,x2:585,y2:y,stroke:"#edf0f5"});
        add("text",{x:25,y:y+4,"font-size":10,fill:"#8992a4","text-anchor":"end"},i*step);
    }
    const points=series.map((r,i)=>{
        const x=bar?38+(i+.5)*547/series.length:38+i*547/Math.max(1,series.length-1);
        const y=165-(Number(r.count)||0)/max*140;
        return {x,y,r};
    });
    if(bar){
        points.forEach(p=>{
            const w=Math.min(60,547/series.length*.6);
            add("rect",{x:p.x-w/2,y:p.y,width:w,height:165-p.y,rx:3,fill:"#6580c8"});
        });
    }else{
        add("polyline",{points:points.map(p=>`${p.x},${p.y}`).join(" "),
            fill:"none",stroke:"#5975bf","stroke-width":2.5});
        points.forEach(p=>add("circle",{cx:p.x,cy:p.y,r:2.5,fill:"#5975bf"}));
    }
    points.forEach((p,i)=>{
        if(i%Math.max(1,Math.ceil(points.length/5))===0||i===points.length-1)
            add("text",{x:p.x,y:185,fill:"#8992a4","font-size":9,"text-anchor":"middle"},(
        p.r.name.length===16
            ?p.r.name.slice(11)
            :p.r.name.length===7
                ?periodReportLabel(p.r.name)
                :p.r.name.slice(5)
    ));
    });
    target.append(svg);
}

async function dashboard(){
    heading("Overview","System overview and platform health.");
    const [d,adminCount]=await Promise.all([
        data("dashboard"),
        adminAccountApi("/admin/administrator-count")
            .then(result=>result.total_administrators)
            .catch(()=>{console.error("Administrator count unavailable");return null;})
    ]);
    const stats=E("div","","stats");
    stats.append(
        metric("Active Students",d.active_students,"Registered active students","#647cc2"),
        metric("Courses Listed",d.courses,"Available courses","#4a96d6"),
        metric("Active Templates",d.active_templates,"Notification templates","#3dab83"),
        metric("Total Administrators",adminCount,"Registered administrators","#d69448")
    );
    view.append(stats);
    const g=E("div","","dashboard-grid");
    
    const t=panel("Active Students Over Time");
    t.append(E("small","Recorded focus activity - Last 30 days","muted"));
    chart(t,d.active_students_over_time);
    g.style.gridTemplateColumns="1fr";
    g.append(t);view.append(g);
    const bottom=E("div","","dashboard-grid bottom-grid");
    

    const auditLink = allowed("audit")
        ? link(
            "View Audit Log",
            "/admin/audit",
            "button secondary small ux-view-audit"
        )
        : null;

    if(auditLink){

        auditLink.insertAdjacentHTML(
            "beforeend",
            '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M7 17 17 7M7 7h10v10"/></svg>'
        );

    }

    const a=panel(
        "Recent Activity",
        auditLink
    );

    a.classList.add("ux-recent-activity-v2");

    const activityList=E(
        "div",
        "",
        "ux-recent-activity-list"
    );

    const latest=Array.isArray(d.recent_activity)
        ? [...d.recent_activity]
            .sort((x,y)=>

                new Date(y.Timestamp) -
                new Date(x.Timestamp)

            )
            .slice(0,2)
        : [];

    function activityIcon(action){

        const name=String(action || "")
            .toLowerCase();

        let path;

        if(/login|logout|authentication|access/.test(name)){

            path='<rect x="5" y="10" width="14" height="11" rx="2"/><path d="M8 10V7a4 4 0 0 1 8 0v3"/>';

        }else if(/course/.test(name)){

            path='<path d="M12 7c-3-3-6-3-10-3v15c4 0 7 0 10 3 3-3 6-3 10-3V4c-4 0-7 0-10 3zM12 7v15"/>';

        }else if(/notification|template/.test(name)){

            path='<path d="M18 8a6 6 0 0 0-12 0c0 7-3 7-3 9h18c0-2-3-2-3-9M10 21h4"/>';

        }else if(/admin|student|account|user|role/.test(name)){

            path='<circle cx="12" cy="8" r="4"/><path d="M4 21v-2a7 7 0 0 1 7-7h2a7 7 0 0 1 7 7v2"/>';

        }else{

            path='<rect x="5" y="3" width="14" height="18" rx="2"/><path d="M9 8h6M9 12h6M9 16h4"/>';

        }

        return '<svg width="21" height="21" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'+path+'</svg>';

    }

    latest.forEach(x=>{

        const item=E(
            "div",
            "",
            "ux-recent-record"
        );

        const symbol=E(
            "div",
            "",
            "ux-recent-record-icon"
        );

        symbol.innerHTML=activityIcon(
            x.ActionType
        );

        const content=E(
            "div",
            "",
            "ux-recent-record-content"
        );

        content.append(

            E(
                "strong",
                auditActionName(x.ActionType)
            ),

            E(
                "p",
                (x.AdminName || "Administrator")+
                " - "+
                (x.AffectedRecord || "Administrative activity")
            ),

            E(
                "small",
                formatDate(x.Timestamp)
            )

        );

        item.append(symbol,content);

        if(allowed("audit")){

            const arrow=link(
                "",
                "/admin/audit",
                "ux-recent-record-arrow"
            );

            arrow.title="View Audit Log";

            arrow.setAttribute(
                "aria-label",
                "View audit log details"
            );

            arrow.innerHTML=
                '<svg width="19" height="19" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m9 18 6-6-6-6"/></svg>';


            

            item.classList.add(
                "ux-recent-clickable"
            );

            item.setAttribute("role", "link");

            item.setAttribute("tabindex", "0");

            item.setAttribute(
                "aria-label",
                "View audit log: " +
                auditActionName(x.ActionType)
            );

            arrow.setAttribute("tabindex", "-1");

            arrow.removeAttribute("title");

            item.append(arrow);

            item.addEventListener("click", event=>{

                if(event.target.closest("a")){
                    return;
                }

                arrow.click();

            });

            item.addEventListener("keydown", event=>{

                if(event.target !== item) return;

                if(
                    event.key === "Enter" ||
                    event.key === " "
                ){

                    event.preventDefault();

                    arrow.click();

                }

            });


        }

        activityList.append(item);

    });

    if(!latest.length){

        activityList.append(

            E(
                "p",

                d.recent_activity===null

                    ? "Audit activity unavailable."

                    : "No activity recorded yet.",

                "ux-recent-empty"
            )

        );

    }

    a.append(activityList);

    const q=panel("Quick Actions");
    q.classList.add("ux-quick-actions-aligned");

    const actions=E("div","","quick-actions");
    if(!readOnly&&allowed("courses")){
        actions.append(link("+ Add Course","/admin/courses?action=add","button"));
    }
    if(!readOnly&&allowed("notifications"))
        actions.append(link("+ New Template","/admin/notifications?action=add"));
    
    
    if (allowed("usage")) {
        actions.append(
            link("View Reports", "/admin/usage")
        );
    }
    

    if(!actions.children.length)actions.append(E("p","No permitted actions.","muted"));
    q.append(actions);bottom.append(a,q);view.append(bottom);
    if(d.report_errors&&Object.keys(d.report_errors).length)
        view.append(E("div",Object.values(d.report_errors).join(" - "),"notice"));
}

function courseFields(r={}){
    return [

        {key:"CourseName",label:"Course name",value:r.CourseName},
        {key:"CreditHours",label:"Credit hours",type:"number",value:r.CreditHours??3}
    ];
}

function courseEditor(r=null){
    editor(r?"Edit Course":"Add Course",courseFields(r||{}),
        p=>api(r?`courses/${r.CourseID}`:"courses",r?"PATCH":"POST",p));
}

function parseCSV(text){
    const result=[];let row=[],field="",quoted=false;
    for(let i=0;i<text.length;i++){
        const c=text[i];
        if(c==='"'){
            if(quoted&&text[i+1]==='"'){field+='"';i++}
            else quoted=!quoted;
        }else if(c===","&&!quoted){row.push(field);field=""}
        else if(c==="\n"&&!quoted){row.push(field);result.push(row);row=[];field=""}
        else if(c!=="\r"||quoted)field+=c;
    }
    if(quoted)throw Error("Invalid CSV quotation");
    if(field||row.length){row.push(field);result.push(row)}
    return result.filter(r=>r.some(x=>x.trim()));
}

function importCourses(){
    const f=E("input");f.type="file";f.accept=".csv";
    f.onchange=async()=>{
        try{
            const lines=parseCSV((await f.files[0].text()).replace(/^\uFEFF/,""));
            const h=lines.shift().map(x=>x.trim().toLowerCase());
            const keys=["coursename","credithours"];
            if(!keys.every(k=>h.includes(k)))throw Error("Required CSV headers: CourseName, CreditHours");
            const records=lines.map(r=>({

                CourseName:r[h.indexOf("coursename")]?.trim(),
                CreditHours:Number(r[h.indexOf("credithours")])
            }));
            if(!records.length||records.length>200)throw Error("Import 1?200 courses at a time.");
            if(records.some(r=>!r.CourseName||!Number.isInteger(r.CreditHours)||r.CreditHours<1||r.CreditHours>30))
                throw Error("Invalid course data in CSV.");
            if(!(await portalConfirm({
        title: "Import Courses?",
        description: "Import the selected CSV file into the course catalogue.",
        record: records.length + " courses",
        detail: "Please confirm that the course information is correct.",
        action: "Import",
        danger: false
    })))return;
            const d=await api("courses/import","POST",{records});
            message(`Imported ${d.imported} courses.`);
            await load();
        }catch(e){message(e.message,true)}
    };
    f.click();
}

async function courses(){
    const actions=readOnly?[]:[
        B("Import CSV",importCourses,"secondary"),
        B("+ Add Course",()=>courseEditor())
    ];
    heading("Courses","Maintain the master course list used across UniXStudy.",actions);
    const records=rows(await data("courses"));
    const tools=E("div","","panel toolbar");
    const search=E("input");search.type="search";search.placeholder="Search course name...";
    const filter=E("select");
    ["All","Active","Archived"].forEach(v=>{const o=E("option",v);o.value=v;filter.append(o)});
    tools.append(search,filter);view.append(tools);
    const target=E("div");view.append(target);
    function render(){
        const q=search.value.toLowerCase();
        const filtered=records.filter(r=>
            `${r.CourseName}`.toLowerCase().includes(q)&&
            (filter.value==="All"||(filter.value==="Archived"?r.Trash:!r.Trash)));
        target.replaceChildren(table(filtered,[
            ["Course Name","CourseName"],
            ["Credits","CreditHours"],["Status",r=>status(!r.Trash,"Active","Archived")],
            ["Last Modified",r=>formatDate(r.ModifiedDate)]
        ],readOnly?null:r=>[
            B("Edit",()=>courseEditor(r),"secondary small"),
            ...(!r.Trash?[B("Archive",async()=>{
                if(!(await portalConfirm({
        title: "Archive Course?",
        description: "Are you sure you want to archive this course?",
        record: r.CourseName,
        detail: "The course will be marked as archived. Existing student records will be retained.",
        action: "Archive",
        danger: true
    })))return;
                await api(`courses/${r.CourseID}`,"DELETE");
                message("Course archived.");await load();
            },"danger small")]:[])
        ]));
    }
    search.oninput=render;filter.onchange=render;render();
    const action=new URLSearchParams(location.search).get("action");
    if(action&&!readOnly){
        history.replaceState(null,"",location.pathname);
        if(action==="add")courseEditor();
        if(action==="import")message("Click Import CSV to select the file.");
    }
}

function templatePayload(r){
    return {
        TemplateName:r.TemplateName,
        TriggerRule:r.TriggerRule,
        MessageBody:r.MessageBody,
        IsActive:!!r.IsActive
    };
}

function templateEditor(r=null){
    const v=r||{};
    editor(r?"Edit Template":"New Template",[
        {key:"TemplateName",label:"Template name",value:v.TemplateName},
        {key:"TriggerRule",label:"Trigger rule",value:v.TriggerRule},
        {key:"MessageBody",label:"Message body",value:v.MessageBody,type:"textarea"},
        {key:"IsActive",label:"Active",value:r?!!v.IsActive:true,type:"checkbox"}
    ],p=>api(r?`notifications/${r.TemplateID}`:"notifications",r?"PATCH":"POST",p));
}

async function notifications(){
    heading("Notification Rules","Configure templates and trigger conditions used to notify students.",
        readOnly?[]:[B("+ New Template",()=>templateEditor())]);
    const list=rows(await data("notifications"));
    if(!list.length)view.append(E("div","No notification templates.","empty"));
    list.forEach(r=>{
        const card=E("article","","rule-card");
        const top=E("div","","panel-heading");
        const title=E("div",r.TemplateName,"rule-title");
        title.append(status(r.IsActive));
        const controls=E("div","","actions");
        if(!readOnly)controls.append(
            toggle(r.IsActive,async checked=>{
                await api(`notifications/${r.TemplateID}`,"PATCH",{...templatePayload(r),IsActive:checked});
                await load();
            }),
            B("Edit",()=>templateEditor(r),"secondary small"),
            B("Duplicate",async()=>{
                const p=templatePayload(r);
                p.TemplateName=p.TemplateName.slice(0,93)+" (Copy)";
                p.IsActive=false;
                await api("notifications","POST",p);await load();
            },"secondary small"),
            B("Delete",async()=>{
                if(!(await portalConfirm({
        title: "Delete Template?",
        description: "Are you sure you want to delete this notification template?",
        record: r.TemplateName,
        detail: "Templates used by existing notifications may be protected.",
        action: "Delete",
        danger: true
    })))return;
                await api(`notifications/${r.TemplateID}`,"DELETE");await load();
            },"danger small")
        );
        top.append(title,controls);
        card.append(top,E("p","Trigger: "+r.TriggerRule,"muted"),
            E("div",r.MessageBody,"message-body"));
        view.append(card);
    });
    if(!readOnly&&new URLSearchParams(location.search).get("action")==="add"){
        history.replaceState(null,"",location.pathname);templateEditor();
    }
}

async function students(){
    heading("Users","View and manage registered student accounts.");
    const records=rows(await data("students"));
    const toolbar=E("div","","panel toolbar");
    const search=E("input");search.type="search";search.placeholder="Search by name or email...";
    toolbar.append(search);
    let activeFilter="All";
    const target=E("div");
    ["All","Active","Deactivated"].forEach(label=>{
        toolbar.append(B(label,()=>{
            activeFilter=label;
            toolbar.querySelectorAll("button").forEach(x=>x.classList.toggle("selected",x.textContent===label));
            render();
        },"tab"+(label==="All"?" selected":"")));
    });
    view.append(toolbar,target);
    function render(){
        const q=search.value.toLowerCase();
        const list=records.filter(r=>
            `${r.FullName} ${r.Email}`.toLowerCase().includes(q)&&
            (activeFilter==="All"||(activeFilter==="Active"?r.IsActive:!r.IsActive)));
        target.replaceChildren(table(list,[
            ["Name","FullName"],["Email","Email"],["Programme","Programme"],
            ["Year","YearOfStudy"],["Status",r=>status(r.IsActive,"Active","Deactivated")],
            ["Joined",r=>formatDate(r.CreatedDate)]
        ],readOnly?null:r=>[
            B(r.IsActive?"Deactivate":"Activate",async()=>{
                if(!(await portalConfirm({
        title: r.IsActive ? "Deactivate Account?" : "Activate Account?",
        description: "Confirm the change to this student account.",
        record: r.FullName,
        detail: r.IsActive
            ? "The student account will be marked as deactivated."
            : "The student account will be marked as active.",
        action: r.IsActive ? "Deactivate" : "Activate",
        danger: r.IsActive
    })))return;
                await api(`students/${r.StudentID}`,"PATCH",{
                    FullName:r.FullName,Programme:r.Programme,
                    YearOfStudy:r.YearOfStudy,IsActive:!r.IsActive
                });
                message("Account status updated.");await load();
            },r.IsActive?"danger small":"small")
        ]));
    }
    search.oninput=render;render();
}

function exportCSV(records,name){
    if(!records.length)throw Error("No report records.");
    const keys=Object.keys(records[0]);
    const escape=v=>{
        let s=String(v??"");
        if(/^[=+\-@\t\r]/.test(s))s="'"+s;
        return '"'+s.replaceAll('"','""')+'"';
    };
    const csv=[keys.map(escape).join(","),...records.map(r=>keys.map(k=>escape(r[k])).join(","))].join("\r\n");
    const url=URL.createObjectURL(new Blob([csv],{type:"text/csv;charset=utf-8"}));
    const a=E("a");a.href=url;a.download=name;a.click();
    setTimeout(()=>URL.revokeObjectURL(url),1000);
}

async function reports(){
    heading("Reports","System-wide insights, aggregated and anonymised.");
    const tabs=E("div","","tabs");
    [["usage","System Usage"],["delivery","Notification Delivery"]].forEach(([k,n])=>
        tabs.append(link(n,"/admin/"+k,"button tab"+(PAGE===k?" selected":""))));
    view.append(tabs);
    const d=await data(PAGE);
    if(PAGE==="usage"){
        const grid=E("div","","dashboard-grid");
        const a=panel("Active Users");
        a.append(E("small","Recorded focus activity - Last 30 days","muted"));
        chart(a,d.active_users_trend);
        const b=panel("New Registrations");
        b.append(E("small","By week","muted"));chart(b,d.new_registrations,true);
        grid.append(a,b);view.append(grid);
    }else if(PAGE==="delivery"){
        const list=rows(d);
        const p=panel("Notification Delivery Summary",
            B("Export as CSV",()=>exportCSV(list,"notification_delivery.csv"),"secondary small"));
        p.append(table(list,[
            ["Template","TemplateName"],["Sent","Sent"],["Pending","Pending"],
            ["Failed","Failed"],["Delivery Rate",r=>r.DeliveryRate===null?"?":r.DeliveryRate+"%"]
        ]));view.append(p);
    }else{
        const list=rows(d);
        const p=panel("Academic Risk Distribution");
        riskGraphic(p,["Low","Medium","High","NotAssessed"].map(name=>({
            name,count:list.reduce((s,r)=>s+Number(r[name]||0),0)
        })));
        view.append(p,E("p","Risk by course","subtitle"),table(list,[
            ["Course","CourseName"],["Low Risk","Low"],["Medium Risk","Medium"],
            ["High Risk","High"],["Not Assessed","NotAssessed"]
        ]));
    }
}

async function audit(){
    heading("Audit Log","A complete, timestamped record of administrative changes.");
    const records=rows(await data("audit"));
    const toolbar=E("div","","panel toolbar");
    const search=E("input");search.type="search";search.placeholder="Search actions...";
    const admin=E("select"),action=E("select");
    [[admin,"AdminName","All Admins"],[action,"ActionType","All Types"]].forEach(([s,k,label])=>{
        const all=E("option",label);all.value="";s.append(all);
        [...new Set(records.map(r=>r[k]).filter(Boolean))].sort().forEach(v=>{
            const o=E("option",v);o.value=v;s.append(o);
        });
    });
    const target=E("div");toolbar.append(search,admin,action);view.append(toolbar,target);
    function render(){
        const list=records.filter(r=>
            JSON.stringify(r).toLowerCase().includes(search.value.toLowerCase())&&
            (!admin.value||r.AdminName===admin.value)&&(!action.value||r.ActionType===action.value));
        target.replaceChildren(table(list,[
            ["Timestamp",r=>formatDate(r.Timestamp)],["Admin","AdminName"],
            ["Action",r=>auditActionBadge(r.ActionType)],
            ["Affected Record",uxCourseAuditRecord],
            ["Details",r=>{
                return auditDetails(r);
            }]
        ]));
    }
    search.oninput=admin.onchange=action.onchange=render;render();
}

async function roles(){
    heading(
        "Roles & Permissions",
        "Control administrator access and manage accounts.",
        superAdmin
            ? [B("+ Register Admin",registerAdminDialog)]
            : []
    );
    const list=rows(await data("roles"));
    const modules=[
        ["Dashboard","Dashboard"],
        ["Courses","CourseManagement"],
        ["Notifications","NotificationManagement"],
        ["Users","UserManagement"],
        ["Reports","Reports"],
        ["Audit Log","Audit Log"]
    ];
    const locked=r=>r.RoleName.toLowerCase().replace(/\s/g,"")==="superadmin";
    const columns=[["Role",r=>{
        const e=E("strong",locked(r)?"Super Admin":r.RoleName);
        if(locked(r))e.append(E("span"," Locked","status neutral"));
        return e;
    }]];
    modules.forEach(([name,key])=>{
        columns.push([name,r=>{
            const set=new Set(r.PermittedModules.split(",").map(x=>x.trim()).filter(Boolean));
            if(locked(r)){
        const icon=E("span","","status");
        icon.innerHTML='<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="#268358" stroke-width="2"><circle cx="12" cy="12" r="9"/><path d="m8 12 3 3 5-6"/></svg>';
        icon.title="Full access - Locked";
        return icon;
    }
            return toggle(set.has(key),async on=>{
                const previous=new Set(set);

                if(on)set.add(key);else set.delete(key);

                try{

                    await api(
                        `roles/${r.RoleID}`,
                        "PATCH",
                        {
                            PermittedModules:
                                [...set].join(",")
                        }
                    );

                }catch(error){

                    set.clear();

                    previous.forEach(
                        item=>set.add(item)
                    );

                    throw error;

                }
                r.PermittedModules=[...set].join(",");
                message("Permission updated.");
            },!superAdmin);
        }]);
    });
    const sorted=list.sort((a,b)=>Number(locked(b))-Number(locked(a)));
    view.append(table(sorted,columns));

    if(superAdmin){
        await renderAdministratorAccounts();
    }
    view.append(E("div","The Super Admin role has full access to all modules. Read Only roles cannot modify records. Role changes are recorded in the Audit Log.","notice"));
}

$("profileBtn").onclick=async()=>{
    try{
        const r=await data("profile");
        $("editorTitle").textContent="My Profile";
        $("editorFields").replaceChildren(
            E("p","Name: "+r.FullName),
            E("p","Email: "+r.Email),
            E("p","Role: "+r.RoleName),
            E("p","Permitted modules: "+r.PermittedModules)
        );
        $("editorError").textContent="";
        const save=$("editorForm").querySelector("[type=submit]");
        save.hidden=true;
        $("editor").addEventListener("close",()=>save.hidden=false,{once:true});
        $("editor").showModal();
    }catch(e){message(e.message,true)}
};

const icons={
    dashboard:'<rect x="3" y="3" width="7" height="7" rx="1"/><rect x="14" y="3" width="7" height="7" rx="1"/><rect x="3" y="14" width="7" height="7" rx="1"/><rect x="14" y="14" width="7" height="7" rx="1"/>',
    courses:'<path d="M3 5h6a3 3 0 0 1 3 3v13a4 4 0 0 0-4-3H3zM21 5h-6a3 3 0 0 0-3 3v13a4 4 0 0 1 4-3h5z"/>',
    notifications:'<path d="M18 8a6 6 0 0 0-12 0c0 7-3 7-3 9h18c0-2-3-2-3-9M10 21h4"/>',
    students:'<circle cx="9" cy="7" r="3"/><path d="M3 21v-3a6 6 0 0 1 12 0v3M17 4a3 3 0 0 1 0 6M18 14a5 5 0 0 1 3 5v2"/>',
    risk:'<path d="M3 3v18h18M8 16v-5M13 16V7M18 16V4"/>',
    audit:'<rect x="5" y="4" width="14" height="17" rx="2"/><path d="M9 3h6v4H9zM9 12h6M9 16h6"/>',
    roles:'<path d="M12 3 3 7v5c0 5 5 8 9 10 4-2 9-5 9-10V7z"/>',
    profile:'<circle cx="12" cy="12" r="9"/><circle cx="12" cy="9" r="3"/><path d="M6 19a6 6 0 0 1 12 0"/>',
    logout:'<path d="M10 3H4v18h6M10 12h11M17 8l4 4-4 4"/>'
};
document.querySelectorAll("[data-icon]").forEach(x=>{
    x.innerHTML=`<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round">${icons[x.dataset.icon]||icons.risk}</svg>`;
});

async function load(){
    view.replaceChildren(E("div","Loading...","empty"));
    try{
        view.replaceChildren();
        const fn={
            dashboard,courses,notifications,students,
            risk:reports,usage:reports,delivery:reports,audit,roles
        }[PAGE];
        if(!fn)throw Error("Page not available");
        await fn();
    }catch(e){
        view.append(E("div",e.message,"notice"));
        message(e.message,true);
    }
}


// AJAX_PORTAL_V2_START

const ajaxPages = {
    dashboard: "Dashboard",
    courses: "Courses",
    notifications: "Notification Rules",
    students: "Users",
    risk: "Reports",
    usage: "Reports",
    delivery: "Reports",
    audit: "Audit Log",
    roles: "Roles & Permissions"
};

let ajaxQueue = Promise.resolve();

function skeletonBlock(width="100%",height="12px",round=false){

    const el=E("div","","skeleton");

    el.style.width=width;
    el.style.height=height;

    if(round)el.style.borderRadius="50%";

    return el;
}

function skeletonCard(widths){

    const card=E("div","","skeleton-card");

    widths.forEach(([w,h])=>{
        card.append(skeletonBlock(w,h));
    });

    return card;
}

function showSkeleton(page){

    view.classList.remove("page-ready");
    view.setAttribute("aria-busy","true");

    const wrap=E("div","","skeleton-layout");

    const head=E("div","","skeleton-heading");

    head.append(
        skeletonBlock("160px","24px"),
        skeletonBlock("290px","10px")
    );

    wrap.append(head);

    if(page==="dashboard"){

        const stats=E("div","","stats");

        for(let i=0;i<4;i++){
            stats.append(skeletonCard([
                ["75%","10px"],
                ["40%","32px"],
                ["85%","10px"]
            ]));
        }

        wrap.append(stats);

        const grid=E("div","","dashboard-grid");

        grid.append(
            skeletonCard([
                ["45%","16px"],
                ["65%","10px"],
                ["100%","16px"],
                ["85%","10px"],
                ["85%","10px"],
                ["85%","10px"]
            ]),
            skeletonCard([
                ["55%","16px"],
                ["38%","10px"],
                ["100%","190px"]
            ])
        );

        wrap.append(grid);

        const bottom=E(
            "div","","dashboard-grid bottom-grid"
        );

        bottom.append(
            skeletonCard([
                ["42%","16px"],
                ["100%","30px"],
                ["100%","30px"],
                ["80%","30px"]
            ]),
            skeletonCard([
                ["44%","16px"],
                ["100%","32px"],
                ["100%","32px"],
                ["100%","32px"]
            ])
        );

        wrap.append(bottom);

    }else if(page==="notifications"){

        const list=E("div","","skeleton-rules");

        for(let i=0;i<4;i++){

            list.append(skeletonCard([
                ["35%","18px"],
                ["55%","10px"],
                ["100%","35px"]
            ]));

        }

        wrap.append(list);

    }else if(page==="usage"||page==="risk"){

        const tabs=E("div","","toolbar");

        for(let i=0;i<3;i++)
            tabs.append(
                skeletonBlock("130px","30px")
            );

        wrap.append(tabs);

        const charts=E("div","","dashboard-grid");

        for(let i=0;i<2;i++){

            charts.append(skeletonCard([
                ["40%","16px"],
                ["55%","10px"],
                ["100%","220px"]
            ]));

        }

        wrap.append(charts);

    }else{

        const tools=E("div","","panel toolbar");

        tools.append(
            skeletonBlock("240px","34px"),
            skeletonBlock("90px","34px"),
            skeletonBlock("90px","34px")
        );

        wrap.append(tools);

        const table=E("div","","panel table-panel");

        for(let i=0;i<8;i++){

            const row=E(
                "div","","skeleton-table-row"
            );

            for(let j=0;j<6;j++)
                row.append(
                    skeletonBlock(
                        j===0?"75%":"90%",
                        i===0?"9px":"13px"
                    )
                );

            table.append(row);

        }

        wrap.append(table);

    }

    view.replaceChildren(wrap);
}


// ============================================
// Toast popup
// ============================================

message = function(text,error=false){

    let host=$("portalToastHost");

    if(!host){

        host=E("div");
        host.id="portalToastHost";

        document.body.append(host);

    }

    const toast=E(
        "div","","portal-toast"+(error?" error":"")
    );

    toast.setAttribute(
        "role",error?"alert":"status"
    );

    const icon=E(
        "span",error?"!":"\\u2713","portal-toast-icon"
    );

    const body=E("div","","portal-toast-body");

    body.append(
        E("strong",error?"Unable to complete":"Success"),
        E("p",String(text))
    );

    const close=E(
        "button","\\u00D7","portal-toast-close"
    );

    close.type="button";
    close.setAttribute("aria-label","Dismiss message");
    close.onclick=()=>toast.remove();

    toast.append(icon,body,close);
    host.append(toast);

    setTimeout(
        ()=>toast.remove(),
        error?6500:3500
    );
};


// ============================================
// AJAX data prefetch
// ============================================

const originalDataRequest=data;

let prefetchedPage=null;
let prefetchedResponse=null;

const originalRenderers={
    dashboard,
    courses,
    notifications,
    students,
    risk:reports,
    usage:reports,
    delivery:reports,
    audit,
    roles
};

const originalApi=api;

api = async function(path,method="GET",payload=null){

    if(
        method==="GET" &&
        path==="data/"+prefetchedPage &&
        prefetchedResponse!==null
    ){

        const response=prefetchedResponse;

        prefetchedResponse=null;
        prefetchedPage=null;

        return response;

    }

    return originalApi(path,method,payload);

};


// ============================================
// Page content update
// ============================================

async function renderAjaxPage(showLoading){

    const current=PAGE;
    const renderer=originalRenderers[current];

    if(!renderer)return;

    if(showLoading){
        showSkeleton(current);
    }

    try{

        // Fetch first so skeleton remains visible
        // until actual data is available.

        const result=await originalApi(
            "data/"+current
        );

        prefetchedPage=current;
        prefetchedResponse=result;

        view.replaceChildren();

        await renderer();

        view.classList.add("page-ready");

    }catch(error){

        if(showLoading){

            view.replaceChildren();

            const errorPanel=E(
                "div","","panel"
            );

            errorPanel.append(
                E("h2","Unable to load page"),
                E("p",error.message,"muted"),
                B("Try Again",()=>load(true))
            );

            view.append(errorPanel);

        }

        message(error.message,true);

    }finally{

        prefetchedPage=null;
        prefetchedResponse=null;

        view.removeAttribute("aria-busy");

    }

}


// Mutation refreshes do not show a full skeleton.

load = function(showLoading=false){

    const operation=ajaxQueue.then(
        ()=>renderAjaxPage(showLoading)
    );

    ajaxQueue=operation.catch(()=>{});

    return operation;

};


// ============================================
// Update sidebar, header and URL
// ============================================

function updateNavigation(page){

    $("headerTitle").textContent=
        ajaxPages[page]||page;

    document.title=
        (ajaxPages[page]||page)+" | UniXStudy";

    const selectedPage=
        ["risk","usage","delivery"].includes(page)
            ?"usage":page;

    document.querySelectorAll(
        ".sidebar nav a"
    ).forEach(a=>{

        const key=new URL(
            a.href,location.origin
        ).pathname.split("/").pop();

        const selected=key===selectedPage;

        a.classList.toggle(
            "selected",selected
        );

        if(selected){
            a.setAttribute("aria-current","page");
        }else{
            a.removeAttribute("aria-current");
        }

    });

}


function navigateAjax(url,push=true){

    const target=new URL(url,location.origin);

    const page=target.pathname
        .split("/")
        .filter(Boolean)
        .pop();

    if(!ajaxPages[page]||!allowed(page)){
        return;
    }

    ajaxQueue=ajaxQueue.catch(()=>{}).then(
        async()=>{

            if($("editor").open){
                $("editor").close();
            }

            PAGE=page;

            if(push){

                history.pushState(
                    {page},
                    "",
                    target.pathname+target.search
                );

            }

            updateNavigation(page);

            document.querySelector("main").scrollTop=0;

            await renderAjaxPage(true);

        }
    );

    return ajaxQueue;

}


// Intercept internal admin navigation only.

document.addEventListener("click",event=>{

    const a=event.target.closest("a[href]");

    if(!a)return;

    if(
        event.button!==0 ||
        event.ctrlKey ||
        event.metaKey ||
        event.shiftKey ||
        event.altKey ||
        a.target==="_blank" ||
        a.hasAttribute("download")
    )return;

    const url=new URL(a.href,location.origin);

    if(url.origin!==location.origin)return;

    const match=url.pathname.match(
        /^\/admin\/([^/]+)$/
    );

    if(!match||!ajaxPages[match[1]])return;

    event.preventDefault();

    navigateAjax(url,true);

});


// Browser back and forward navigation.

window.addEventListener("popstate",()=>{

    navigateAjax(location.href,false);

});


// ============================================
// Button spinner
// ============================================

const originalButtonFactory=B;

B = function(text,fn,cls=""){

    const button=originalButtonFactory(
        text,
        fn,
        cls
    );

    button.onclick=async()=>{

        if(button.disabled)return;

        button.disabled=true;

        const oldNodes=[
            ...button.childNodes
        ];

        const spinner=E(
            "span","","button-spinner"
        );

        button.prepend(spinner);
        button.classList.add("is-loading");

        try{

            await fn();

        }catch(error){

            message(error.message,true);

        }finally{

            button.replaceChildren(...oldNodes);

            button.disabled=false;

            button.classList.remove(
                "is-loading"
            );

        }

    };

    return button;

};


// ============================================
// Modal save spinner
// ============================================

const originalEditor=editor;

editor = function(title,fields,save){

    originalEditor(title,fields,async payload=>{

        const btn=$("editorForm").querySelector(
            "[type=submit]"
        );

        const oldText=btn.textContent;

        btn.replaceChildren(
            E("span","","button-spinner"),
            document.createTextNode("Saving...")
        );

        btn.classList.add("is-loading");

        try{

            return await save(payload);

        }finally{

            btn.textContent=oldText;

            btn.classList.remove(
                "is-loading"
            );

        }

    });

};


// Initial page load.

history.replaceState(
    {page:PAGE},
    "",
    location.href
);

updateNavigation(PAGE);

load(true);

// AJAX_PORTAL_V2_END




function displayRole(role){

    const normal=String(role)
        .toLowerCase()
        .replace(/\s/g,"");

    if(normal==="superadmin")return "Super Admin";
    if(normal==="readonly")return "Read Only";

    return role;
}

async function selfProfileApi(
    suffix="data",
    method="GET",
    payload=null
){

    const options={
        method,
        credentials:"same-origin"
    };

    if(payload!==null){

        options.headers={
            "Content-Type":"application/json"
        };

        options.body=JSON.stringify(payload);
    }

    const response=await fetch(
        "/admin/self-profile/"+suffix,
        options
    );

    const result=await response.json();

    if(!response.ok){

        throw Error(
            typeof result.detail==="string"
                ?result.detail
                :JSON.stringify(result.detail)
        );
    }

    return result;
}

function profileField(
    label,key,value="",
    type="text",readonly=false
){

    const field=E("label",label,"profile-field");

    const input=E("input");

    input.name=key;
    input.type=type;
    input.value=value??"";
    input.readOnly=readonly;
    input.required=!readonly;

    if(type==="password"){

        const wrap=E(
            "div","","profile-password-wrap"
        );

        input.autocomplete=key==="current_password"
            ?"current-password"
            :"new-password";

        const show=B("Show",()=>{

            const hidden=input.type==="password";

            input.type=hidden?"text":"password";

            show.textContent=hidden?"Hide":"Show";

        },"secondary");

        // Keep password visibility toggle immediate.

        show.onclick=()=>{

            const hidden=input.type==="password";

            input.type=hidden?"text":"password";

            show.textContent=hidden?"Hide":"Show";
        };

        wrap.append(input,show);
        field.append(wrap);

    }else{

        field.append(input);

    }

    return field;
}

function updateAccountHeader(name,role){

    if($("accountName"))
        $("accountName").textContent=name;

    if($("accountRole"))
        $("accountRole").textContent=displayRole(role);

    if($("accountAvatar"))
        $("accountAvatar").textContent=
            name.slice(0,1).toUpperCase();
}

async function renderProfile(){

    const d=await selfProfileApi();

    updateAccountHeader(d.FullName,d.RoleName);

    heading(
        "My Profile",
        "Manage your administrator account and security."
    );

    const layout=E("div","","profile-layout");

    const identity=E(
        "section","","panel"
    );

    const top=E(
        "div","","profile-identity"
    );

    const avatar=E(
        "div",
        d.FullName.slice(0,1).toUpperCase(),
        "profile-avatar"
    );

    const details=E("div");

    const name=E(
        "div",d.FullName,"profile-name"
    );

    details.append(
        name,
        E("span",displayRole(d.RoleName),"profile-role"),
        status(d.IsActive)
    );

    top.append(avatar,details);

    identity.append(
        top,
        E("h2","Personal Information")
    );

    const form=E("form","","profile-form");

    form.append(
        profileField(
            "Full Name","full_name",d.FullName
        ),
        profileField(
            "Email Address","email",d.Email,"email",true
        ),
        profileField(
            "Account Role","role",
            displayRole(d.RoleName),"text",true
        ),
        profileField(
            "Admin Since","created",
            formatDate(d.CreatedDate),"text",true
        )
    );

    const save=E("button","Save Changes");

    save.type="submit";

    const actions=E(
        "div","","profile-actions"
    );

    actions.append(save);

    form.append(actions);

    form.onsubmit=async event=>{

        event.preventDefault();

        save.disabled=true;

        save.replaceChildren(
            E("span","","button-spinner"),
            document.createTextNode("Saving...")
        );

        try{

            const fullName=form.elements
                .namedItem("full_name").value.trim();

            const result=await selfProfileApi(
                "data","PATCH",
                {full_name:fullName}
            );

            name.textContent=result.FullName;

            avatar.textContent=result.FullName
                .slice(0,1).toUpperCase();

            updateAccountHeader(
                result.FullName,
                result.RoleName
            );

            message("Profile updated successfully.");

        }catch(error){

            message(error.message,true);

        }finally{

            save.disabled=false;
            save.textContent="Save Changes";

        }
    };

    identity.append(form);

    const security=panel("Security");

    security.append(
        E("p",
            "Change your account password.",
            "subtitle"
        )
    );

    const passwords=E(
        "form","","profile-form"
    );

    passwords.append(
        profileField(
            "Current Password",
            "current_password",
            "",
            "password"
        ),
        profileField(
            "New Password",
            "new_password",
            "",
            "password"
        ),
        profileField(
            "Confirm New Password",
            "confirm_password",
            "",
            "password"
        ),
        E(
            "p",
            "Use at least 12 characters. You will need to sign in again after changing your password.",
            "profile-help"
        )
    );

    const change=E(
        "button","Change Password"
    );

    change.type="submit";

    const passwordActions=E(
        "div","","profile-actions"
    );

    passwordActions.append(change);
    passwords.append(passwordActions);

    passwords.onsubmit=async event=>{

        event.preventDefault();

        const payload={};

        passwords.querySelectorAll("input")
            .forEach(input=>{
                payload[input.name]=input.value;
            });

        if(payload.new_password.length<12){

            message(
                "Password must contain at least 12 characters.",
                true
            );

            return;
        }

        if(
            payload.new_password !==
            payload.confirm_password
        ){

            message("Passwords do not match.",true);
            return;
        }

        change.disabled=true;

        change.replaceChildren(
            E("span","","button-spinner"),
            document.createTextNode("Updating...")
        );

        try{

            await selfProfileApi(
                "password","POST",payload
            );

            passwords.reset();

            message(
                "Password changed. Please sign in again."
            );

            setTimeout(()=>{
                location.href="/admin/login";
            },1200);

        }catch(error){

            message(error.message,true);

        }finally{

            change.disabled=false;
            change.textContent="Change Password";
        }
    };

    security.append(passwords);

    layout.append(identity,security);

    view.append(layout);
}


// Profile-specific skeleton.

const existingSkeleton=showSkeleton;

showSkeleton=function(page){

    if(page!=="profile"){

        return existingSkeleton(page);

    }

    view.setAttribute("aria-busy","true");

    const wrap=E(
        "div","","profile-layout skeleton-layout"
    );

    wrap.append(
        skeletonBlock("160px","24px"),
        skeletonBlock("270px","12px"),
        skeletonCard([
            ["76px","76px"],
            ["45%","20px"],
            ["30%","12px"],
            ["100%","1px"],
            ["100%","42px"],
            ["100%","42px"],
            ["100%","42px"]
        ]),
        skeletonCard([
            ["30%","18px"],
            ["100%","42px"],
            ["100%","42px"],
            ["100%","42px"]
        ])
    );

    view.replaceChildren(wrap);
};


// Add profile to existing AJAX navigation.

ajaxPages.profile="My Profile";

const existingRenderAjaxPage=renderAjaxPage;

renderAjaxPage=async function(showLoading){

    if(PAGE!=="profile"){

        return existingRenderAjaxPage(
            showLoading
        );
    }

    try{

        if(showLoading)showSkeleton("profile");

        // Prepare content off-screen while loading.

        const profile=await selfProfileApi();

        view.replaceChildren();

        await renderProfileFromData(profile);

        view.classList.add("page-ready");

    }catch(error){

        view.replaceChildren(
            E("div",error.message,"notice"),
            B("Try Again",()=>load(true))
        );

        message(error.message,true);

    }finally{

        view.removeAttribute("aria-busy");
    }
};

async function renderProfileFromData(profile){

    const original=selfProfileApi;

    selfProfileApi=async function(
        suffix="data",
        method="GET",
        payload=null
    ){

        if(suffix==="data"&&method==="GET")
            return profile;

        return original(suffix,method,payload);
    };

    try{

        await renderProfile();

    }finally{

        selfProfileApi=original;

    }
}


const originalUpdateNavigation=updateNavigation;

updateNavigation=function(page){

    originalUpdateNavigation(page);

    $("profileBtn").classList.toggle(
        "selected",page==="profile"
    );
};


const originalNavigateAjax=navigateAjax;

navigateAjax=function(url,push=true){

    const target=new URL(url,location.origin);

    if(target.pathname!=="/admin/profile"){

        return originalNavigateAjax(url,push);

    }

    ajaxQueue=ajaxQueue.catch(()=>{}).then(async()=>{

        if($("editor").open)
            $("editor").close();

        PAGE="profile";

        if(push){

            history.pushState(
                {page:"profile"},
                "",
                "/admin/profile"
            );

        }

        updateNavigation("profile");

        document.querySelector("main").scrollTop=0;

        await renderAjaxPage(true);
    });

    return ajaxQueue;
};


// Replace old broken profile popup handler.

$("profileBtn").onclick=()=>{

    navigateAjax("/admin/profile");

};


// Format initial account role label.

if($("accountRole")){

    $("accountRole").textContent=
        displayRole($("accountRole").textContent.trim());
}

updateNavigation(PAGE);


// PORTAL_CONFIRM_V1_START

function portalConfirm(options){

    return new Promise(resolve=>{

        const dialog=E(
            "dialog","","portal-confirm"
        );

        const top=E(
            "div","","confirm-top"
        );

        const symbol=E(
            "div",
            options.danger?"!":"?",
            "confirm-symbol"+
                (options.danger?" danger-symbol":"")
        );

        const close=E(
            "button","\u00D7","confirm-close"
        );

        close.type="button";
        close.setAttribute("aria-label","Close");

        top.append(symbol,close);

        const title=E(
            "h2",options.title
        );

        title.id="confirm-dialog-title";

        dialog.setAttribute(
            "aria-labelledby",
            title.id
        );

        const description=E(
            "p",options.description,
            "confirm-description"
        );

        dialog.append(
            top,title,description
        );

        if(options.record){

            dialog.append(
                E(
                    "div",
                    options.record,
                    "confirm-record"
                )
            );

        }

        if(options.detail){

            dialog.append(
                E(
                    "p",
                    options.detail,
                    "confirm-detail"
                )
            );

        }

        const footer=E(
            "div","","confirm-footer"
        );

        const cancel=E(
            "button",
            "Cancel",
            "confirm-cancel"
        );

        const accept=E(
            "button",
            options.action||"Confirm",
            options.danger
                ?"confirm-accept confirm-danger"
                :"confirm-accept"
        );

        cancel.type="button";
        accept.type="button";

        if(options.action==="Restore"){
            accept.classList.add("confirm-restore");
        }

        footer.append(cancel,accept);
        dialog.append(footer);

        let accepted=false;

        cancel.onclick=()=>dialog.close();

        close.onclick=()=>dialog.close();

        accept.onclick=()=>{

            accepted=true;
            dialog.close();

        };

        dialog.addEventListener(
            "close",()=>{

                dialog.remove();
                resolve(accepted);

            },{once:true}
        );

        document.body.append(dialog);

        dialog.showModal();

        cancel.focus();

    });

}

// PORTAL_CONFIRM_V1_END


// ADMIN_FINAL_UI_V1_START

function auditActionName(value){

    const names={
        "Course INSERT":"Course Added",
        "Course UPDATE":"Course Updated",
        "Course DELETE":"Course Deleted",
        "NotificationTemplate INSERT":"Template Created",
        "NotificationTemplate UPDATE":"Template Updated",
        "NotificationTemplate DELETE":"Template Deleted",
        "Role UPDATE":"Permissions Updated",
        "Student UPDATE":"Student Account Updated"
    };

    return names[value]||value;
}

function auditActionBadge(value){

    const label=auditActionName(value);

    let cls="status audit-blue";

    if(/Deleted|Archived|Deactivated|Denied/i.test(label))
        cls="status audit-red";

    else if(/Added|Created|Activated|Registered/i.test(label))
        cls="status audit-green";

    return E("span",label,cls);
}

function uxCourseAuditRecord(row){
    const details=row.Details||{};
    if (/course/i.test(String(row.ActionType||""))) {
        return details.after?.CourseName || details.before?.CourseName || details.CourseName || "Course record";
    }
    return row.AffectedRecord;
}

function auditDetails(row){

    const raw=row.Details||{};
    const before=raw.before||{};
    const after=raw.after||{};

    const labels={
        IsActive:"Account status",
        Trash:"Course status",

        CourseName:"Course name",
        CreditHours:"Credit hours",
        TemplateName:"Template name",
        MessageBody:"Message",
        TriggerRule:"Trigger rule",
        PermittedModules:"Module permissions",
        FullName:"Full name",
        Programme:"Programme",
        YearOfStudy:"Year of study",
        RoleName:"Role"
    };

    function format(key,value){

        if(value===null||value===undefined)
            return "Not set";

        if(key==="IsActive")
            return value?"Active":"Inactive";

        if(key==="Trash")
            return value?"Archived":"Active";

        return String(value);
    }

    const box=E("div","","audit-description");

    const action=auditActionName(row.ActionType);

    const changes=[];

    for(const key of Object.keys(labels)){

        if(
            key in before &&
            key in after &&
            before[key]!==after[key]
        ){

            changes.push(
                labels[key]+": "+
                format(key,before[key])+
                " to "+
                format(key,after[key])
            );

        }
    }

    const descriptions={
        "Account Deactivated":
            "Deactivated the student account.",
        "Account Activated":
            "Reactivated the student account.",
        "Course Archived":
            "Archived the course from the active catalogue.",
        "Course Added":
            "Added a new course to the catalogue.",
        "Course Updated":
            "Updated the course information.",
        "Template Created":
            "Created a notification template.",
        "Template Deleted":
            "Deleted the notification template.",
        "Template Updated":
            "Updated the notification template.",
        "Permissions Updated":
            "Changed the role's module permissions.",
        "Administrator Registered":
            "Registered a new administrator account."
    };

    box.append(
        E("div",descriptions[action]||action)
    );

    changes.forEach(change=>{
        box.append(
            E("div",change,"audit-change")
        );
    });

    if(action==="Administrator Registered"){

        if(after.FullName)
            box.append(E(
                "div",
                "Administrator: "+after.FullName,
                "audit-change"
            ));

        if(after.RoleName)
            box.append(E(
                "div",
                "Role: "+displayRole(after.RoleName),
                "audit-change"
            ));
    }

    return box;
}

async function adminAccountApi(
    path="/admin/administrator-accounts",
    method="GET",
    payload=null
){

    const options={
        method,
        credentials:"same-origin"
    };

    if(payload!==null){

        options.headers={
            "Content-Type":"application/json"
        };

        options.body=JSON.stringify(payload);
    }

    const response=await fetch(path,options);
    const result=await response.json();

    if(!response.ok)
        throw Error(
            typeof result.detail==="string"
                ?result.detail
                :JSON.stringify(result.detail)
        );

    return result;
}

async function renderAdministratorAccounts(){

    const records=await adminAccountApi();

    const p=panel("Administrator Accounts");

    p.style.marginTop="20px";

    p.append(table(records,[
        [
        "Admin Code",
        r=>E(
            "span",
            r.AdminCode || "Not assigned",
            "admin-display-code"
        )
    ],
        ["Full Name","FullName"],
        ["Email Address","Email"],
        ["Role",r=>displayRole(r.RoleName)],
        ["Status",r=>status(r.IsActive)],
        ["Registered",r=>formatDate(r.CreatedDate)]
    ]));

    view.append(p);
}

async function registerAdminDialog(){

    const rolesList=rows(await data("roles"));

    const permittedRoles=rolesList.filter(
        r=>["admin","staff","readonly"].includes(
            r.RoleName.toLowerCase().replace(/\s/g,"")
        )
    );

    if(!permittedRoles.length)
        throw Error("No assignable administrator roles.");

    const dialog=E("dialog","","register-admin-dialog");

    const form=E("form");

    form.append(
        E("h2","Register Administrator"),
        E("p",
            "Create an administrator account and assign a role.",
            "subtitle"
        )
    );

    const fields=E("div","","registration-fields");

    fields.append(
        profileField("Full Name","full_name"),
        profileField("Email Address","email","","email"),
        profileField("Temporary Password","password","","password"),
        profileField("Confirm Password","confirm","","password")
    );

    const roleField=E("label","Account Role","profile-field");

    const select=E("select");
    select.name="role_id";

    permittedRoles.forEach(r=>{

        const option=E(
            "option",
            displayRole(r.RoleName)
        );

        option.value=r.RoleID;

        select.append(option);

    });

    roleField.append(select);
    fields.append(roleField);

    const help=E(
        "p",
        "Use at least 12 characters. Share the temporary password securely with the new administrator.",
        "muted"
    );

    const error=E("div","","registration-error");

    const footer=E("div","","dialog-actions");

    const cancel=B(
        "Cancel",
        ()=>dialog.close(),
        "secondary"
    );

    const submit=E("button","Register Admin");
    submit.type="submit";

    footer.append(cancel,submit);

    form.append(fields,help,error,footer);

    dialog.append(form);

    dialog.addEventListener(
        "close",()=>dialog.remove(),{once:true}
    );

    form.onsubmit=async event=>{

        event.preventDefault();

        const f=form.elements;

        if(f.password.value!==f.confirm.value){

            error.textContent="Passwords do not match.";
            return;

        }

        if(f.password.value.length<12){

            error.textContent=
                "Password must contain at least 12 characters.";
            return;

        }

        submit.disabled=true;
        cancel.disabled=true;

        submit.replaceChildren(
            E("span","","button-spinner"),
            document.createTextNode("Registering...")
        );

        error.textContent="";

        try{

            const result=await adminAccountApi(
                "/admin/administrator-accounts",
                "POST",
                {
                    full_name:f.full_name.value.trim(),
                    email:f.email.value.trim(),
                    password:f.password.value,
                    role_id:Number(f.role_id.value)
                }
            );

            form.reset();
            dialog.close();

            message("Administrator registered successfully.");

            if(!result.audit_recorded)
                message("Account created, but audit recording failed.",true);

            await refreshAdministratorTable();

        }catch(e){

            error.textContent=e.message;

        }finally{

            submit.disabled=false;
            cancel.disabled=false;
            submit.textContent="Register Admin";

        }
    };

    document.body.append(dialog);
    dialog.showModal();
}

// Replace toast rendering with reliable SVG icons.

message=function(text,error=false){

    let host=$("portalToastHost");

    if(!host){

        host=E("div");
        host.id="portalToastHost";
        document.body.append(host);

    }

    const toast=E(
        "div","","portal-toast"+(error?" error":"")
    );

    toast.setAttribute(
        "role",error?"alert":"status"
    );

    const symbol=E("div","","toast-status-icon");

    symbol.innerHTML=error
        ? '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><circle cx="12" cy="12" r="10"/><path d="M12 7v6M12 16v1"/></svg>'
        : '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><circle cx="12" cy="12" r="10"/><path d="m7 12 3 3 7-7"/></svg>';

    const body=E("div","","portal-toast-body");

    body.append(
        E("strong",error?"Unable to complete":"Success"),
        E("p",String(text))
    );

    const close=E("button","","portal-toast-close");

    close.type="button";
    close.setAttribute("aria-label","Dismiss notification");

    close.innerHTML='<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="m6 6 12 12M18 6 6 18"/></svg>';

    close.onclick=()=>toast.remove();

    toast.append(symbol,body,close);

    host.append(toast);

    setTimeout(()=>toast.remove(),error?7000:4000);
};

// ADMIN_FINAL_UI_V1_END


// ADMIN_ACCOUNT_CRUD_V1_START

function protectedAdministrator(record){

    return String(record.RoleName)
        .toLowerCase()
        .replace(/\s/g,"")==="superadmin";
}

function updateAdminAccount(record, payload){

    return adminAccountApi(
        "/admin/administrator-accounts/"+record.AdminID,
        "PATCH",
        payload
    );
}

function adminUpdateMessage(result,text){

    message(text);

    if(!result.audit_recorded){

        message(
            "Account saved, but audit recording failed.",
            true
        );

    }
}


// ==========================================
// Edit administrator
// ==========================================

async function editAdministrator(record){

    if(protectedAdministrator(record))return;

    const roleRecords=rows(await data("roles"));

    const assignable=roleRecords.filter(r=>
        ["admin","staff","readonly"].includes(
            String(r.RoleName)
                .toLowerCase()
                .replace(/\s/g,"")
        )
    );

    if(!assignable.length)
        throw Error("No assignable roles available.");

    const dialog=E(
        "dialog","","register-admin-dialog"
    );

    const form=E("form");

    form.append(
        E("h2","Edit Administrator"),
        E("p",
            "Update administrator details and account role.",
            "subtitle"
        )
    );

    const fields=E(
        "div","","registration-fields"
    );

    fields.append(
        profileField(
            "Full Name",
            "full_name",
            record.FullName
        ),
        profileField(
            "Email Address",
            "email",
            record.Email,
            "email",
            true
        )
    );

    const roleLabel=E(
        "label","Account Role","profile-field"
    );

    const select=E("select");

    select.name="role_id";
    select.required=true;

    assignable.forEach(r=>{

        const option=E(
            "option",
            displayRole(r.RoleName)
        );

        option.value=r.RoleID;

        option.selected=
            Number(r.RoleID)===Number(record.RoleID);

        select.append(option);

    });

    roleLabel.append(select);

    fields.append(roleLabel);

    const error=E(
        "div","","registration-error"
    );

    const footer=E(
        "div","","dialog-actions"
    );

    const cancel=B(
        "Cancel",
        ()=>dialog.close(),
        "secondary"
    );

    const save=E(
        "button","Save Changes"
    );

    save.type="submit";

    footer.append(cancel,save);

    form.append(
        fields,
        E("p",
            "Role changes control which modules this administrator can access.",
            "muted"
        ),
        error,
        footer
    );

    dialog.append(form);

    dialog.addEventListener(
        "close",
        ()=>dialog.remove(),
        {once:true}
    );

    form.onsubmit=async event=>{

        event.preventDefault();

        error.textContent="";

        const name=form.elements
            .namedItem("full_name").value.trim();

        const roleId=Number(select.value);

        if(name.length<2||name.length>100){

            error.textContent="Enter a valid full name.";
            return;

        }

        save.disabled=true;
        cancel.disabled=true;

        save.replaceChildren(
            E("span","","button-spinner"),
            document.createTextNode("Saving...")
        );

        try{

            const result=await updateAdminAccount(
                record,
                {
                    full_name:name,
                    role_id:roleId,
                    is_active:record.IsActive
                }
            );

            dialog.close();

            adminUpdateMessage(
                result,
                "Administrator updated successfully."
            );

            await refreshAdministratorTable();

        }catch(e){

            error.textContent=e.message;

        }finally{

            save.disabled=false;
            cancel.disabled=false;
            save.textContent="Save Changes";

        }
    };

    document.body.append(dialog);

    dialog.showModal();
}


// ==========================================
// Deactivate / Reactivate administrator
// ==========================================

async function changeAdministratorStatus(record){

    if(protectedAdministrator(record))return;

    const active=!record.IsActive;

    const accepted=await portalConfirm({

        title:active
            ?"Reactivate Administrator?"
            :"Deactivate Administrator?",

        description:active
            ?"Reactivate this administrator account?"
            :"Deactivate this administrator account?",

        record:
        (record.AdminCode || "")+
        " - "+record.FullName+
        " - "+record.Email,

        detail:active
            ?"The account will be marked as active."
            :"The account will be marked as inactive. Historical audit records will be retained.",

        action:active?"Reactivate":"Deactivate",

        danger:!active

    });

    if(!accepted)return;

    const result=await updateAdminAccount(
        record,
        {
            full_name:record.FullName,
            role_id:Number(record.RoleID),
            is_active:active
        }
    );

    adminUpdateMessage(
        result,
        active
            ?"Administrator reactivated."
            :"Administrator deactivated."
    );

    await refreshAdministratorTable();
}


// ==========================================
// Searchable administrator account table
// ==========================================

renderAdministratorAccounts=async function(prefetched=null){

    let records=rows(prefetched ?? await adminAccountApi());

    const p=panel("Administrator Accounts");

    p.id="administratorAccountsPanel";

    p.style.marginTop="20px";

    const toolbar=E(
        "div","","toolbar admin-account-toolbar"
    );

    const search=E("input");

    search.type="search";

    search.placeholder=
        "Search name, email or admin code...";

    search.setAttribute(
        "aria-label",
        "Search administrators"
    );

    const roleFilter=E("select");

    roleFilter.setAttribute(
        "aria-label","Filter by role"
    );

    const allRole=E("option","All Roles");

    allRole.value="";

    roleFilter.append(allRole);

    const names=[
        ...new Set(
            records.map(r=>r.RoleName)
                .filter(Boolean)
        )
    ];

    names.sort().forEach(name=>{

        const option=E(
            "option",displayRole(name)
        );

        option.value=name;

        roleFilter.append(option);

    });

    const statusFilter=E("select");

    statusFilter.setAttribute(
        "aria-label","Filter by account status"
    );

    [
        ["","All Status"],
        ["active","Active"],
        ["inactive","Deactivated"]
    ].forEach(([v,label])=>{

        const option=E("option",label);

        option.value=v;

        statusFilter.append(option);

    });

    const clear=B(
        "Reset",
        ()=>{

            search.value="";
            roleFilter.value="";
            statusFilter.value="";

            render();

        },
        "secondary"
    );

    toolbar.append(
        search,
        roleFilter,
        statusFilter,
        clear
    );

    const target=E("div");

    target.id="administratorAccountsTable";

    const summary=E(
        "div","","admin-account-summary"
    );

    p.append(toolbar,target,summary);

    function render(){

        const query=search.value
            .trim()
            .toLowerCase();

        const filtered=records.filter(r=>{

            const text=[
                r.AdminCode,
                r.FullName,
                r.Email,
                displayRole(r.RoleName)
            ].join(" ").toLowerCase();

            return text.includes(query)
                && (
                    !roleFilter.value ||
                    r.RoleName===roleFilter.value
                )
                && (
                    !statusFilter.value ||
                    (
                        statusFilter.value==="active"
                        ?r.IsActive
                        :!r.IsActive
                    )
                );
        });

        target.replaceChildren(
            table(
                filtered,
                [
                    [
        "Admin Code",
        r=>E(
            "span",
            r.AdminCode || "Not assigned",
            "admin-display-code"
        )
    ],
                    ["Full Name","FullName"],
                    ["Email Address","Email"],
                    [
                        "Role",
                        r=>displayRole(r.RoleName)
                    ],
                    [
                        "Status",
                        r=>status(
                            r.IsActive,
                            "Active",
                            "Deactivated"
                        )
                    ],
                    [
                        "Registered",
                        r=>formatDate(r.CreatedDate)
                    ]
                ],
                r=>{

                    if(protectedAdministrator(r)){

                        return [
                            E(
                                "span",
                                "Locked",
                                "status neutral"
                            )
                        ];
                    }

                    return [

                        B(
                            "Edit",
                            ()=>editAdministrator(r),
                            "secondary small"
                        ),

                        B(
                            r.IsActive
                                ?"Deactivate"
                                :"Reactivate",

                            ()=>changeAdministratorStatus(r),

                            r.IsActive
                                ?"danger small"
                                :"small"
                        )

                    ];

                }
            )
        );

        summary.textContent=
            "Showing "+filtered.length+
            " of "+records.length+
            " administrators";

    }

    search.oninput=render;
    roleFilter.onchange=render;
    statusFilter.onchange=render;

    render();

    view.append(p);

    adminTableRefreshHandler=async function(){

        if(!p.isConnected)return;

        const fresh=rows(
            await adminAccountApi()
        );

        if(!p.isConnected)return;

        records=fresh;

        // Preserve current search and status filters.

        const selectedRole=roleFilter.value;

        const allNames=[
            ...new Set(
                records.map(r=>r.RoleName)
                    .filter(Boolean)
            )
        ].sort();

        roleFilter.replaceChildren();

        const all=E("option","All Roles");
        all.value="";
        roleFilter.append(all);

        allNames.forEach(name=>{

            const option=E(
                "option",
                displayRole(name)
            );

            option.value=name;
            roleFilter.append(option);

        });

        if(allNames.includes(selectedRole)){
            roleFilter.value=selectedRole;
        }

        render();

    };
};


// Keep new audit actions readable.

const previousAuditActionName= auditActionName;

auditActionName=function(value){

    return previousAuditActionName(value);

};

// ADMIN_ACCOUNT_CRUD_V1_END


// ADMIN_PARTIAL_AJAX_V1_START

var adminTableRefreshHandler=null;

async function refreshAdministratorTable(){

    const panel=$("administratorAccountsPanel");

    if(PAGE!=="roles" || !panel)return;

    if(typeof adminTableRefreshHandler!=="function")
        return;

    const main=document.querySelector("main");

    const oldScroll=main?main.scrollTop:0;

    const tableContainer=$(
        "administratorAccountsTable"
    );

    panel.setAttribute("aria-busy","true");

    if(tableContainer){
        tableContainer.classList.add(
            "admin-table-updating"
        );
    }

    try{

        await adminTableRefreshHandler();

    }catch(error){

        message(
            "Changes were saved, but the table could not be updated. "+
            error.message,
            true
        );

    }finally{

        panel.removeAttribute("aria-busy");

        if(tableContainer){

            tableContainer.classList.remove(
                "admin-table-updating"
            );

        }

        if(main && PAGE==="roles" && panel.isConnected){

            main.scrollTop=oldScroll;

        }
    }
}

// ADMIN_PARTIAL_AJAX_V1_END


// ROLES_PARALLEL_LOADING_V1_START

const previousRolesSkeleton=showSkeleton;

showSkeleton=function(page){

    if(page!=="roles"){
        return previousRolesSkeleton(page);
    }

    view.classList.remove("page-ready");
    view.setAttribute("aria-busy","true");

    const wrap=E("div","","skeleton-layout");

    const head=E("div","","skeleton-heading");

    head.append(
        skeletonBlock("220px","25px"),
        skeletonBlock("340px","11px")
    );

    wrap.append(head);

    function makeSkeletonTable(count,columns){

        const p=E("div","","panel table-panel");

        for(let i=0;i<count;i++){

            const row=E(
                "div","","skeleton-table-row"
            );

            row.style.gridTemplateColumns=
                `repeat(${columns},minmax(0,1fr))`;

            for(let j=0;j<columns;j++){

                row.append(
                    skeletonBlock(
                        j===0?"75%":"65%",
                        i===0?"10px":"17px"
                    )
                );

            }

            p.append(row);
        }

        return p;
    }

    // Permission matrix skeleton.

    wrap.append(makeSkeletonTable(5,7));

    // Administrator account skeleton.

    if(superAdmin){

        const accounts=E(
            "section","","panel"
        );

        accounts.style.marginTop="20px";

        accounts.append(
            skeletonBlock("200px","19px")
        );

        const tools=E("div","","toolbar");

        tools.style.marginTop="20px";

        tools.append(
            skeletonBlock("250px","34px"),
            skeletonBlock("120px","34px"),
            skeletonBlock("120px","34px")
        );

        accounts.append(
            tools,
            makeSkeletonTable(4,7)
        );

        wrap.append(accounts);
    }

    view.replaceChildren(wrap);
};


const previousRolesRender=renderAjaxPage;

renderAjaxPage=async function(showLoading){

    if(PAGE!=="roles"){

        return previousRolesRender(showLoading);

    }

    showSkeleton("roles");

    try{

        // Fetch both datasets concurrently.

        const [roleData,accountData]=await Promise.all([

            originalApi("data/roles"),

            superAdmin
                ? adminAccountApi()
                : Promise.resolve([])

        ]);

        prefetchedPage="roles";
        prefetchedResponse=roleData;

        const originalAccountRenderer=
            renderAdministratorAccounts;

        renderAdministratorAccounts=async function(){

            return originalAccountRenderer(
                accountData
            );

        };

        // Keep both sections invisible until
        // the complete page is rendered.

        view.style.visibility="hidden";

        try{

            view.replaceChildren();

            await originalRenderers.roles();

        }finally{

            renderAdministratorAccounts=
                originalAccountRenderer;

            view.style.visibility="";

        }

        view.classList.add("page-ready");

    }catch(error){

        view.style.visibility="";

        const panel=E("div","","panel");

        panel.append(
            E("h2","Unable to load page"),
            E("p",error.message,"muted"),
            B("Try Again",()=>load(true))
        );

        view.replaceChildren(panel);

        message(error.message,true);

    }finally{

        prefetchedPage=null;
        prefetchedResponse=null;

        view.removeAttribute("aria-busy");
    }

};

// ROLES_PARALLEL_LOADING_V1_END


// REPORT_SLIDING_TABS_V1_START

const reportIcons = {

    usage:
        '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M5 20V13M12 20V4M19 20V9"/></svg>',

    delivery:
        '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M18 8a6 6 0 0 0-12 0c0 7-3 7-3 9h18c0-2-3-2-3-9M10 21h4"/></svg>'

};

let reportRequestVersion = 0;

function createReportTabs(page){

    const tabs=E(
        "div","","report-segment"
    );

    tabs.id="reportSegment";

    tabs.setAttribute(
        "aria-label","Report navigation"
    );

    const indicator=E(
        "div","","report-segment-indicator"
    );

    tabs.append(indicator);

    [
        ["usage","System Usage"],
        ["delivery","Notification Delivery"]

    ].forEach(([key,label])=>{

        const button=E(
            "button","","report-segment-option"
        );

        button.type="button";

        button.dataset.report=key;

        const icon=E("span","","report-tab-icon");

        icon.innerHTML=reportIcons[key];

        button.append(
            icon,
            E("span",label)
        );

        button.onclick=()=>{

            if(key===PAGE &&
                !view.querySelector(".report-error"))
                return;

            navigateAjax("/admin/"+key);

        };

        tabs.append(button);

    });

    return tabs;

}


function setReportSegment(page){

    const tabs=$("reportSegment");

    if(!tabs)return;

    tabs.classList.toggle(
        "delivery-selected",
        page==="delivery"
    );

    tabs.querySelectorAll(
        "[data-report]"
    ).forEach(button=>{

        const selected=
            button.dataset.report===page;

        button.classList.toggle(
            "selected",selected
        );

        button.setAttribute(
            "aria-pressed",
            String(selected)
        );

    });

}


// ==========================================
// 2. REPORT CONTENT SKELETON
// ==========================================

function reportContentSkeleton(target,page){

    const wrap=E(
        "div","","skeleton-layout"
    );

    if(page==="delivery"){

        const stats=E(
            "div","","stats"
        );

        for(let i=0;i<4;i++){

            stats.append(
                skeletonCard([
                    ["70%","11px"],
                    ["40%","28px"],
                    ["85%","10px"]
                ])
            );

        }

        wrap.append(stats);

    }

    const grid=E(
        "div","","report-chart-grid"
    );

    for(let i=0;i<2;i++){

        grid.append(
            skeletonCard([
                ["45%","17px"],
                ["60%","11px"],
                ["100%","220px"]
            ])
        );

    }

    wrap.append(grid);

    if(page==="delivery"){

        wrap.append(
            skeletonCard([
                ["35%","17px"],
                ["100%","35px"],
                ["100%","35px"],
                ["100%","35px"]
            ])
        );

    }

    target.replaceChildren(wrap);

    target.setAttribute(
        "aria-busy","true"
    );

}


// ==========================================
// 3. NOTIFICATION CHART DATA
// ==========================================

const deliveryColors={

    Sent:"#319d78",
    Pending:"#e9ab4f",
    Failed:"#d75d6b"

};

function notificationCount(record,key){

    const value=
        record[key] ??
        record[key.toLowerCase()];

    if(value===undefined ||
       value===null ||
       value==="")
        throw Error("Missing delivery count: "+key);

    const number=Number(value);

    if(!Number.isFinite(number) || number<0)
        throw Error("Invalid delivery count: "+key);

    return number;

}


function deliveryTotals(records){

    return records.reduce((totals,record)=>{

        for(const key of Object.keys(totals)){

            totals[key]+=
                notificationCount(record,key);

        }

        return totals;

    },{

        Sent:0,
        Pending:0,
        Failed:0

    });

}


// ==========================================
// 4. DONUT CHART
// ==========================================

function deliveryDonut(records){

    const totals=deliveryTotals(records);

    const total=
        totals.Sent+
        totals.Pending+
        totals.Failed;

    const wrapper=E(
        "div","","delivery-donut-layout"
    );

    const ring=E(
        "div","","delivery-donut"
    );

    if(total>0){

        const sentEnd=
            totals.Sent/total*100;

        const pendingEnd=
            (totals.Sent+totals.Pending)/
            total*100;

        ring.style.background=
            `conic-gradient(
                ${deliveryColors.Sent}
                0% ${sentEnd}%,

                ${deliveryColors.Pending}
                ${sentEnd}% ${pendingEnd}%,

                ${deliveryColors.Failed}
                ${pendingEnd}% 100%
            )`;

    }else{

        ring.style.background="#e8ecf3";

    }

    const centre=E(
        "div","","delivery-donut-centre"
    );

    centre.append(

        E("strong",String(total)),

        E("small","Notifications")

    );

    ring.append(centre);

    ring.setAttribute("role","img");

    ring.setAttribute(
        "aria-label",
        `Sent ${totals.Sent}, Pending ${totals.Pending}, Failed ${totals.Failed}`
    );

    const legend=E(
        "div","","delivery-legend"
    );

    Object.entries(totals).forEach(
        ([label,value])=>{

            const line=E(
                "div","","delivery-legend-row"
            );

            const dot=E(
                "span","","delivery-legend-dot"
            );

            dot.style.background=
                deliveryColors[label];

            const percentage=total
                ? (value/total*100).toFixed(1)
                : "0.0";

            line.append(

                dot,

                E("span",label),

                E("strong",
                    `${value} (${percentage}%)`
                )

            );

            legend.append(line);

        }
    );

    wrapper.append(ring,legend);

    if(total===0){

        wrapper.append(
            E("p",
                "No recorded notification deliveries.",
                "muted"
            )
        );

    }

    return wrapper;

}


// ==========================================
// 5. STACKED BAR CHART
// ==========================================

function deliveryStackedBars(records){

    const wrapper=E(
        "div","","delivery-stacked-list"
    );

    if(!records.length){

        wrapper.append(
            E("div",
                "No notification data available.",
                "empty"
            )
        );

        return wrapper;
    }

    const maximum=Math.max(

        1,

        ...records.map(r=>

            notificationCount(r,"Sent")+

            notificationCount(r,"Pending")+

            notificationCount(r,"Failed")

        )

    );

    records.forEach(record=>{

        const line=E(
            "div","","delivery-template-row"
        );

        const counts={

            Sent:notificationCount(record,"Sent"),

            Pending:notificationCount(record,"Pending"),

            Failed:notificationCount(record,"Failed")

        };

        const total=
            counts.Sent+
            counts.Pending+
            counts.Failed;

        const heading=E(
            "div","","delivery-template-label"
        );

        heading.append(

            E("strong",
                record.TemplateName ||
                "Unnamed template"
            ),

            E("span",String(total))

        );

        const track=E(
            "div","","delivery-bar-track"
        );

        Object.entries(counts).forEach(
            ([key,value])=>{

                if(value===0)return;

                const segment=E(
                    "div","","delivery-bar-section"
                );

                segment.style.width=
                    `${value/maximum*100}%`;

                segment.style.background=
                    deliveryColors[key];

                segment.title=
                    `${key}: ${value}`;

                track.append(segment);

            }
        );

        track.setAttribute(
            "aria-label",
            `Sent ${counts.Sent}, Pending ${counts.Pending}, Failed ${counts.Failed}`
        );

        line.append(heading,track);

        wrapper.append(line);

    });

    return wrapper;

}


// ==========================================
// 6. RENDER NOTIFICATION DELIVERY
// ==========================================

function renderDeliveryReport(target,response){

    const records=rows(response);

    if(!Array.isArray(response) &&
       !Array.isArray(response.records) &&
       !Array.isArray(response.items)){

        throw Error("Unexpected delivery report response");

    }

    const totals=deliveryTotals(records);

    const total=
        totals.Sent+
        totals.Pending+
        totals.Failed;

    const rate=total

        ? (totals.Sent/total*100)
            .toFixed(1)+"%"

        : "N/A";

    const stats=E(
        "div","","stats"
    );

    stats.append(

        metric(
            "Sent",
            totals.Sent,
            "Successfully delivered",
            deliveryColors.Sent
        ),

        metric(
            "Pending",
            totals.Pending,
            "Awaiting delivery",
            deliveryColors.Pending
        ),

        metric(
            "Failed",
            totals.Failed,
            "Unsuccessful deliveries",
            deliveryColors.Failed
        ),

        metric(
            "Delivery Rate",
            rate,
            "Sent / all recorded notifications",
            "#526db4"
        )

    );

    const grid=E(
        "div","","report-chart-grid"
    );

    const donut=panel("Delivery Status");

    donut.append(

        E("p",
            "Overall notification distribution",
            "subtitle"
        ),

        deliveryDonut(records)

    );

    const bars=panel(
        "Delivery by Template"
    );

    bars.append(

        E("p",
            "Sent, pending and failed notifications",
            "subtitle"
        ),

        deliveryStackedBars(records)

    );

    grid.append(donut,bars);

    const summary=panel(

        "Notification Delivery Summary",

        B(
            "Export as CSV",

            ()=>exportCSV(
                records,
                "notification_delivery.csv"
            ),

            "secondary small"
        )

    );

    summary.append(

        table(records,[

            ["Template","TemplateName"],

            ["Sent",r=>
                String(notificationCount(r,"Sent"))
            ],

            ["Pending",r=>
                String(notificationCount(r,"Pending"))
            ],

            ["Failed",r=>
                String(notificationCount(r,"Failed"))
            ],

            ["Delivery Rate",r=>{

                const sent=
                    notificationCount(r,"Sent");

                const total=
                    sent+
                    notificationCount(r,"Pending")+
                    notificationCount(r,"Failed");

                return total

                    ? E("span",
                        (sent/total*100).toFixed(1)+"%",
                        "status neutral"
                    )

                    : "N/A";

            }]

        ])

    );

    target.replaceChildren(
        stats,
        grid,
        summary
    );

}


// ==========================================
// 7. SYSTEM USAGE REPORT
// ==========================================

function renderUsageReport(target,response){

    const grid=E(
        "div","","report-chart-grid"
    );

    const active=panel("Active Users");

    active.append(

        E("p",
            "Recorded focus activity - "+
            (response.report_period?.granularity || "Daily"),
            "subtitle"
        )

    );

    chart(
        active,
        response.active_users_trend
    );

    const registrations=panel(
        "New Registrations"
    );

    registrations.append(

        E("p",
            (response.report_period?.granularity || "Weekly")+
            " registrations",
            "subtitle"
        )

    );

    chart(
        registrations,
        response.new_registrations,
        true
    );

    grid.append(
        active,
        registrations
    );

    target.replaceChildren(grid);

}


// ==========================================
// 8. KEEP TABS MOUNTED DURING AJAX
// ==========================================





let selectedReportPeriod = "monthly";

function reportToday(){

    const parts = new Intl.DateTimeFormat(
        "en-GB",
        {
            timeZone:"Asia/Kuala_Lumpur",
            year:"numeric",
            month:"2-digit",
            day:"2-digit"
        }
    ).formatToParts(new Date());

    const p = Object.fromEntries(
        parts.map(x=>[x.type,x.value])
    );

    return `${p.year}-${p.month}-${p.day}`;
}

let selectedReportDate = reportToday();


function reportPeriodLabel(meta){

    if(!meta)return "";

    const start = reportDateLabel(
        meta.start_date
    );

    const end = reportDateLabel(
        meta.end_date
    );

    const period = meta.period[0].toUpperCase()+
        meta.period.slice(1);

    return `${period} Report | ${start}`+
        (start===end?"":" - "+end)+
        " (MYT)";
}



function reportRange(period, anchor){
    const start = new Date(anchor + 'T12:00:00Z');
    if (!Number.isFinite(start.getTime())) throw Error('Invalid report date.');
    if (period === 'weekly') start.setUTCDate(start.getUTCDate() - (start.getUTCDay()+6)%7);
    if (period === 'monthly') start.setUTCDate(1);
    if (period === 'yearly') start.setUTCMonth(0,1);
    const end = new Date(start);
    if (period === 'daily') end.setUTCDate(end.getUTCDate()+1);
    else if (period === 'weekly') end.setUTCDate(end.getUTCDate()+7);
    else if (period === 'monthly') end.setUTCMonth(end.getUTCMonth()+1);
    else if (period === 'yearly') end.setUTCFullYear(end.getUTCFullYear()+1);
    else throw Error('Invalid report period.');
    const last = new Date(end); last.setUTCDate(last.getUTCDate()-1);
    return {period,start_date:start.toISOString().slice(0,10),end_date:last.toISOString().slice(0,10),timezone:'MYT',granularity:period==='daily'?'Hourly':period==='yearly'?'Monthly':'Daily'};
}
function reportWeekKey(anchor){
    const d = new Date(anchor+'T12:00:00Z');
    d.setUTCDate(d.getUTCDate()+3-(d.getUTCDay()+6)%7);
    const y=d.getUTCFullYear();
    const first=new Date(Date.UTC(y,0,1,12));
    return y+'-W'+String(Math.ceil(((d-first)/86400000+1)/7)).padStart(2,'0');
}
function reportWeekAnchor(value){
    const m=/^(\d{4})-W(\d{2})$/.exec(value);
    if(!m) throw Error('Invalid reporting week.');
    const d=new Date(Date.UTC(Number(m[1]),0,4,12));
    d.setUTCDate(d.getUTCDate()-(d.getUTCDay()+6)%7+7*(Number(m[2])-1));
    const iso=d.toISOString().slice(0,10);
    if(reportWeekKey(iso)!==value) throw Error('Invalid reporting week.');
    return iso;
}
function changeReportDate(direction){
    const d=new Date(reportRange(selectedReportPeriod,selectedReportDate).start_date+'T12:00:00Z');
    if(selectedReportPeriod==='daily') d.setUTCDate(d.getUTCDate()+direction);
    else if(selectedReportPeriod==='weekly') d.setUTCDate(d.getUTCDate()+7*direction);
    else if(selectedReportPeriod==='monthly') d.setUTCMonth(d.getUTCMonth()+direction);
    else d.setUTCFullYear(d.getUTCFullYear()+direction);
    const candidate=d.toISOString().slice(0,10);
    if(candidate<=reportToday() && candidate>='1900-01-01') selectedReportDate=candidate;
}

function reportWeeklyRanges(year, today){
    const d=new Date(Date.UTC(year,0,4,12));
    d.setUTCDate(d.getUTCDate()-(d.getUTCDay()+6)%7);
    const format=new Intl.DateTimeFormat('en-GB',{day:'numeric',month:'short',year:'numeric',timeZone:'UTC'});
    const options=[];
    while(Number(reportWeekKey(d.toISOString().slice(0,10)).slice(0,4))===year){
        const start=d.toISOString().slice(0,10);
        if(start>today)break;
        if(start>='1900-01-01'){
            const end=new Date(d);end.setUTCDate(end.getUTCDate()+6);
            options.push([start,format.format(d)+' – '+format.format(end)]);
        }
        d.setUTCDate(d.getUTCDate()+7);
    }
    return options;
}

function ensureReportPeriodFilter(page){
    const content=$("reportContent");
    if(!content)return;
    let filter=$("reportPeriodFilter");
    if(!filter){
        filter=E("div","","panel report-period-filter");
        filter.id="reportPeriodFilter"; content.before(filter);
    }
    filter.replaceChildren();
    const left=E("div","","report-period-left");
    left.append(E("strong","Report Period"));
    const group=E("div","","report-period-options");
    for(const [key,label] of [["daily","Daily"],["weekly","Weekly"],["monthly","Monthly"],["yearly","Yearly"]]){
        const button=E("button",label,"report-period-option"); button.type="button";
        button.classList.toggle("selected",key===selectedReportPeriod);
        button.setAttribute("aria-pressed",String(key===selectedReportPeriod));
        button.onclick=()=>{if(key!==selectedReportPeriod){selectedReportPeriod=key;renderSlidingReport(PAGE);}};
        group.append(button);
    }
    left.append(group);
    const right=E("div","","report-period-date");
    right.style.flexWrap='wrap';
    const prev=E("button","‹","report-date-arrow");
    const next=E("button","›","report-date-arrow");
    prev.type=next.type='button';
    prev.setAttribute('aria-label','Previous period');next.setAttribute('aria-label','Next period');
    const original=selectedReportDate;
    changeReportDate(-1);prev.disabled=original===selectedReportDate;selectedReportDate=original;
    changeReportDate(1);next.disabled=original===selectedReportDate;selectedReportDate=original;
    prev.onclick=()=>{changeReportDate(-1);renderSlidingReport(PAGE);};
    next.onclick=()=>{changeReportDate(1);renderSlidingReport(PAGE);};
    const today=reportToday();
    const meta=reportRange(selectedReportPeriod,selectedReportDate);
    const choose=(anchor)=>{
        if(!/^\d{4}-\d{2}-\d{2}$/.test(anchor)||anchor>today||anchor<'1900-01-01'){
            message('Invalid or future reporting period.',true);ensureReportPeriodFilter(page);return;
        }
        selectedReportDate=anchor;renderSlidingReport(PAGE);
    };
    const select=(label,options,value)=>{
        const node=E('select','','report-date-input');
        node.setAttribute('aria-label',label);node.style.width='auto';node.style.minWidth='0';
        for(const [v,t] of options){const option=E('option',t);option.value=v;node.append(option);}
        node.value=value;return node;
    };
    right.append(prev);
    if(selectedReportPeriod==='daily'){
        const picker=E('input','','report-date-input');
        picker.type='date';picker.lang='en-GB';
        picker.value=selectedReportDate;picker.max=today;picker.min='1900-01-01';
        picker.setAttribute('aria-label','Select reporting day');
        picker.onchange=()=>{if(picker.value)choose(picker.value);};
        right.append(picker);
    }else if(selectedReportPeriod==='weekly'){
        const year=Number(reportWeekKey(meta.start_date).slice(0,4));
        const lastYear=Number(reportWeekKey(today).slice(0,4));
        const years=[];
        for(let y=lastYear;y>=1900;y--)years.push([String(y),String(y)]);
        const options=reportWeeklyRanges(year,today);
        const yearPicker=select('Reporting year',years,String(year));
        const weekPicker=select('Select reporting date range',options,meta.start_date);
        weekPicker.style.maxWidth='100%';
        weekPicker.style.minWidth='0';
        weekPicker.title='Choose a Monday to Sunday date range';
        weekPicker.onchange=()=>{if(weekPicker.value)choose(weekPicker.value);};
        yearPicker.onchange=()=>{
            const target=reportWeeklyRanges(Number(yearPicker.value),today);
            if(!target.length){ensureReportPeriodFilter(page);return;}
            const index=Math.max(0,options.findIndex(row=>row[0]===meta.start_date));
            choose(target[Math.min(index,target.length-1)][0]);
        };
        right.append(yearPicker,weekPicker);
    }else{
        const year=meta.start_date.slice(0,4),month=meta.start_date.slice(5,7);
        const years=[];for(let y=Number(today.slice(0,4));y>=1900;y--)years.push([String(y),String(y)]);
        const yearPicker=select('Report year',years,year);
        if(selectedReportPeriod==='monthly'){
            const months=[];const max=year===today.slice(0,4)?Number(today.slice(5,7)):12;
            for(let m=1;m<=max;m++)months.push([String(m).padStart(2,'0'),new Intl.DateTimeFormat('en-GB',{month:'long',timeZone:'UTC'}).format(new Date(Date.UTC(2000,m-1,1)))]);
            const monthPicker=select('Report month',months,month);
            monthPicker.onchange=()=>choose(yearPicker.value+'-'+monthPicker.value+'-01');
            yearPicker.onchange=()=>{const m=yearPicker.value===today.slice(0,4)&&monthPicker.value>today.slice(5,7)?today.slice(5,7):monthPicker.value;choose(yearPicker.value+'-'+m+'-01');};
            right.append(monthPicker,yearPicker);
        }else{yearPicker.onchange=()=>choose(yearPicker.value+'-01-01');right.append(yearPicker);}
    }
    right.append(next);
    const controls=E('div','','report-period-controls'); controls.append(left,right);
    const range=E('p',reportPeriodLabel(meta)+' · Loading…','report-period-caption');range.id='reportSelectedRange';
    filter.append(controls,range);
}
function verifySelectedReport(response,page,expected){
    const meta=response?.report_period;
    if(!meta||['period','start_date','end_date','timezone','granularity'].some(k=>meta[k]!==expected[k]))throw Error('Report period does not match the selected dates. No data displayed.');
    const start=new Date(expected.start_date+'T00:00:00Z'),end=new Date(expected.end_date+'T00:00:00Z');
    const labels=[]; const d=new Date(start);
    if(expected.period==='daily'){
        for(let h=0;h<24;h++)labels.push(expected.start_date+' '+String(h).padStart(2,'0')+':00');
    }else if(expected.period==='yearly'){
        for(let m=0;m<12;m++)labels.push(expected.start_date.slice(0,4)+'-'+String(m+1).padStart(2,'0'));
    }else{while(d<=end){labels.push(d.toISOString().slice(0,10));d.setUTCDate(d.getUTCDate()+1);}}
    const check=(rows,fields)=>{
        if(!Array.isArray(rows)||rows.length!==labels.length||rows.some((r,i)=>r.name!==labels[i]||fields.some(k=>!Number.isInteger(r[k])||r[k]<0)))throw Error('Invalid or incomplete reporting data. No data displayed.');
    };
    if(page==='usage'){check(response.active_users_trend,['count']);check(response.new_registrations,['count']);}
    else{
        const fields=['Sent','Pending','Failed'];check(response.timeline,fields);
        if(!Array.isArray(response.records)||response.records.some(r=>fields.some(k=>!Number.isInteger(r[k])||r[k]<0)))throw Error('Invalid delivery summary.');
        for(const k of fields){if(response.records.reduce((a,r)=>a+r[k],0)!==response.timeline.reduce((a,r)=>a+r[k],0))throw Error('Delivery summary does not match the selected period.');}
    }
}
async function fetchSelectedReport(page,query){
    const controller=new AbortController();const timer=setTimeout(()=>controller.abort(),30000);
    try{
        const r=await fetch('/admin/ui/data/'+page+'?'+query.toString(),{credentials:'same-origin',cache:'no-store',signal:controller.signal});
        if(r.status===401)throw Error('Session expired. Please sign in again.');
        const body=await r.json();if(!r.ok)throw Error(typeof body.detail==='string'?body.detail:'Unable to load report (HTTP '+r.status+').');
        return body;
    }catch(e){if(e.name==='AbortError')throw Error('Report request timed out. Please try again.');throw e;}
    finally{clearTimeout(timer);}
}

function updateReportPeriodLabel(response){

    const label=$("reportSelectedRange");

    if(label){

        label.textContent=reportPeriodLabel(
            response.report_period
        );

    }

}


function periodReportLabel(value){

    const text=String(value);

    if(/^\d{4}-\d{2}-\d{2} \d{2}:00$/.test(text)){

        return text.slice(11);

    }

    if(/^\d{4}-\d{2}$/.test(text)){

        return new Date(
            text+"-01T12:00:00Z"
        ).toLocaleString(
            "en-GB",
            {month:"short",timeZone:"UTC"}
        );

    }

    return reportDateLabel(text);

}


async function renderSlidingReport(page){

    const requestVersion=
        ++reportRequestVersion;

    let content=$("reportContent");

    if(!content || !content.isConnected){

        view.replaceChildren();

        heading(

            "Reports",

            "System-wide insights, aggregated and anonymised."

        );

        const tabs=createReportTabs(page);

        content=E(
            "div","","report-content"
        );

        content.id="reportContent";

        view.append(tabs,content);

    }

    setReportSegment(page);

    ensureReportPeriodFilter(page);

    reportContentSkeleton(content,page);

    try{

        const expected=reportRange(selectedReportPeriod,selectedReportDate);
        const query=new URLSearchParams({period:expected.period,anchor:expected.start_date});
        const response=await fetchSelectedReport(page,query);

        if(
            requestVersion!==reportRequestVersion ||
            PAGE!==page ||
            !content.isConnected
        )return;

        verifySelectedReport(response,page,expected);
        updateReportPeriodLabel(response);

        if(page==="delivery"){

            renderDeliveryReport(
                content,response
            );

        }else{

            renderUsageReport(
                content,response
            );

        }

        content.classList.remove(
            "report-content-ready"
        );

        void content.offsetWidth;

        content.classList.add(
            "report-content-ready"
        );

    }catch(error){

        if(
            requestVersion!==reportRequestVersion ||
            PAGE!==page ||
            !content.isConnected
        )return;

        const errorPanel=E(
            "div","","panel report-error"
        );

        errorPanel.append(

            E("h2","Unable to load report"),

            E("p",error.message,"muted"),

            B("Try Again",
                ()=>renderSlidingReport(page)
            )

        );

        content.replaceChildren(errorPanel);
        const range=$('reportSelectedRange');
        if(range)range.textContent=reportPeriodLabel(reportRange(selectedReportPeriod,selectedReportDate))+' · Unable to load';
        message(error.message,true);

    }finally{

        if(requestVersion===reportRequestVersion){

            content.removeAttribute(
                "aria-busy"
            );

        }

    }

}


// Preserve all other AJAX renderers.

const previousReportAjaxRender=
    renderAjaxPage;

renderAjaxPage=async function(showLoading){

    if(["usage","delivery"].includes(PAGE)){

        return renderSlidingReport(PAGE);

    }

    reportRequestVersion++;

    return previousReportAjaxRender(
        showLoading
    );

};

// REPORT_SLIDING_TABS_V1_END


// COURSE_RESTORE_UI_V1_START

function courseArchived(record){

    return record.Trash===true;

}


async function changeCourseStatus(
    record,
    refreshTable
){

    const restoring=courseArchived(record);

    const confirmed=await portalConfirm({

        title:restoring
            ?"Restore Course?"
            :"Archive Course?",

        description:restoring
            ?"Restore this course to the active catalogue?"
            :"Are you sure you want to archive this course?",

        record:
            record.CourseName,

        detail:restoring
            ?"The course will become active again."
            :"Existing student records will be retained.",

        action:restoring
            ?"Restore"
            :"Archive",

        danger:!restoring

    });

    if(!confirmed)return;

    if(restoring){

        await api(
            `courses/${record.CourseID}/restore`,
            "POST"
        );

    }else{

        await api(
            `courses/${record.CourseID}`,
            "DELETE"
        );

    }

    message(
        restoring
            ?"Course restored successfully."
            :"Course archived successfully."
    );

    await refreshTable();

}


// Replace only the Courses page renderer.

courses=async function(){

    const actions=readOnly?[]:[

        B(
            "Import CSV",
            importCourses,
            "secondary"
        ),

        B(
            "+ Add Course",
            ()=>courseEditor()
        )

    ];

    heading(

        "Courses",

        "Maintain the master course list used across UniXStudy.",

        actions

    );

    let records=rows(
        await data("courses")
    );

    const toolbar=E(
        "div","","panel toolbar"
    );

    const search=E("input");

    search.type="search";

    search.placeholder=
        "Search course name...";

    const filter=E("select");

    [
        "All",
        "Active",
        "Archived"

    ].forEach(value=>{

        const option=E(
            "option",value
        );

        option.value=value;

        filter.append(option);

    });

    const target=E("div");

    target.id="courseTableContainer";

    const summary=E(
        "div","","course-table-summary"
    );

    toolbar.append(

        search,

        filter,

        B(
            "Reset",
            ()=>{

                search.value="";
                filter.value="All";

                render();

            },
            "secondary"
        )

    );

    view.append(
        toolbar,target,summary
    );


    async function refreshTable(){

        if(!target.isConnected)return;

        target.setAttribute(
            "aria-busy","true"
        );

        try{

            const latest=rows(
                await data("courses")
            );

            if(!target.isConnected)return;

            records=latest;

            render();

        }catch(error){

            message(
                "Changes saved, but the course list could not be refreshed. "+
                error.message,
                true
            );

        }finally{

            target.removeAttribute(
                "aria-busy"
            );

        }
    }


    function editCourseLocal(record=null){

        editor(

            record?"Edit Course":"Add Course",

            courseFields(record||{}),

            async payload=>{

                await api(

                    record
                        ?`courses/${record.CourseID}`
                        :"courses",

                    record?"PATCH":"POST",

                    payload

                );

            }

        );

    }


    function render(){

        const query=search.value
            .trim()
            .toLowerCase();

        const filtered=records.filter(r=>{

            const matches=
                `${r.CourseName}`
                    .toLowerCase()
                    .includes(query);

            const archived=courseArchived(r);

            const statusMatches=

                filter.value==="All" ||

                (
                    filter.value==="Archived"
                        ?archived
                        :!archived
                );

            return matches && statusMatches;

        });

        target.replaceChildren(

            table(

                filtered,

                [

                    ["Course Name","CourseName"],

                    ["Credits","CreditHours"],

                    [
                        "Status",
                        r=>status(
                            !courseArchived(r),
                            "Active",
                            "Archived"
                        )
                    ],

                    [
                        "Last Modified",
                        r=>formatDate(r.ModifiedDate)
                    ]

                ],

                readOnly?null:r=>{

                    if(courseArchived(r)){

                        return [

                            B(

                                "Restore",

                                ()=>changeCourseStatus(
                                    r,
                                    refreshTable
                                ),

                                "restore-course small"

                            )

                        ];

                    }

                    return [

                        B(

                            "Edit",

                            ()=>editCourseLocal(r),

                            "secondary small"

                        ),

                        B(

                            "Archive",

                            ()=>changeCourseStatus(
                                r,
                                refreshTable
                            ),

                            "danger small"

                        )

                    ];

                }

            )

        );

        summary.textContent=

            "Showing "+
            filtered.length+
            " of "+
            records.length+
            " courses";

    }

    search.oninput=render;

    filter.onchange=render;

    render();

    // Allow existing Add/Edit/Import handlers to
    // refresh only the course table.

    window.courseTableRefresh=refreshTable;

    const action=new URLSearchParams(
        location.search
    ).get("action");

    if(action&&!readOnly){

        history.replaceState(
            null,"",location.pathname
        );

        if(action==="add")
            courseEditor();

        if(action==="import")
            message(
                "Click Import CSV to select the file."
            );

    }

};


// Existing AJAX controller uses this renderer.

originalRenderers.courses=courses;


// Keep Add, Edit and Import CSV updates local.

const previousCourseLoad=load;

load=function(showLoading=false){

    if(
        PAGE==="courses" &&
        !showLoading &&
        $("courseTableContainer") &&
        typeof window.courseTableRefresh==="function"
    ){

        return window.courseTableRefresh();

    }

    return previousCourseLoad(showLoading);

};


// COURSE_RESTORE_UI_V1_END




const previousSafeApi = api;

api = async function(...args){

    try{

        return await previousSafeApi(...args);

    }catch(error){

        if(error instanceof SyntaxError){

            throw new Error(
                "Server returned an invalid response. Check the backend terminal."
            );

        }

        throw error;

    }

};


// REPORT_PDF_V1_START

let currentReportSnapshot=null;
let pdfLibraryPromise=null;

function loadReportLibrary(url){

    return new Promise((resolve,reject)=>{

        const script=document.createElement("script");

        script.src=url;

        script.onload=resolve;

        script.onerror=()=>reject(
            Error("Unable to load PDF library.")
        );

        document.head.append(script);

    });

}

function preparePDFLibraries(){

    if(!pdfLibraryPromise){

        pdfLibraryPromise=(async()=>{

            await loadReportLibrary(
                "/static/vendor/jspdf.min.js"
            );

            await loadReportLibrary(
                "/static/vendor/jspdf-autotable.min.js"
            );

            await loadReportLibrary(
                "/static/vendor/html2canvas.min.js"
            );

        })().catch(error=>{

            pdfLibraryPromise=null;

            throw error;

        });

    }

    return pdfLibraryPromise;

}


// ==========================================
// 2. NORMALISE ACTUAL API DATA
// ==========================================

function reportPoint(record){

    const label=record.label ??
        record.date ??
        record.week ??
        record.name ??
        record.Date ??
        record.WeekStart ??
        record.DateLabel;

    const count=record.value ??
        record.count ??
        record.Count ??
        record.Value ??
        record.active_users ??
        record.registrations;

    if(label===undefined ||
       count===undefined ||
       count===null ||
       !Number.isFinite(Number(count))){

        throw Error(
            "Unexpected report data format."
        );

    }

    return {
        Label:String(label),
        Count:Number(count)
    };

}

function reportDateLabel(value){

    const text=String(value);

    const match=text.match(
        /^(\d{4})-(\d{2})-(\d{2})/
    );

    if(match){

        return match[3]+"/"+
            match[2]+"/"+
            match[1];

    }

    return text;

}

function reportDetailSections(page,response){

    if(page==="usage"){

        const daily=response.active_users_trend;

        const weekly=response.new_registrations;

        if(!Array.isArray(daily) ||
           !Array.isArray(weekly)){

            throw Error(
                "System usage details unavailable."
            );

        }

        return [

            {
                title:(response.report_period?.granularity || "Daily")+
                    " Active Users Details",
                columns:[
                    response.report_period?.period==="daily"
                        ?"Time"
                        :response.report_period?.period==="yearly"
                            ?"Month":"Date",
                    "Active Users"
                ],
                records:daily.map(item=>{

                    const p=reportPoint(item);

                    return [
                        periodReportLabel(p.Label),
                        p.Count
                    ];

                })
            },

            {
                title:(response.report_period?.granularity || "Weekly")+
                    " Registration Details",
                columns:[
                    response.report_period?.period==="daily"
                        ?"Time"
                        :response.report_period?.period==="yearly"
                            ?"Month":"Date",
                    "New Registrations"
                ],
                records:weekly.map(item=>{

                    const p=reportPoint(item);

                    return [
                        periodReportLabel(p.Label),
                        p.Count
                    ];

                })
            }

        ];

    }

    const records=rows(response);

    const sections=[

        {
            title:"Notification Delivery Summary",

            columns:[
                "Template",
                "Sent",
                "Pending",
                "Failed",
                "Total",
                "Delivery Rate"
            ],

            records:records.map(record=>{

                const sent=notificationCount(
                    record,"Sent"
                );

                const pending=notificationCount(
                    record,"Pending"
                );

                const failed=notificationCount(
                    record,"Failed"
                );

                const total=sent+pending+failed;

                return [

                    record.TemplateName ||
                        "Unnamed template",

                    sent,
                    pending,
                    failed,
                    total,

                    total
                        ? (sent/total*100)
                            .toFixed(1)+"%"
                        : "N/A"

                ];

            })
        }

    ];

    if(Array.isArray(response.timeline)){

        sections.push({

            title:"Notification Status by "+
                (response.report_period?.granularity || "Daily")+
                " Period",

            columns:[
                response.report_period?.period==="daily"
                    ?"Time"
                    :response.report_period?.period==="yearly"
                        ?"Month":"Date",
                "Sent",
                "Pending",
                "Failed",
                "Total"
            ],

            records:response.timeline.map(row=>[

                periodReportLabel(row.name),

                row.Sent,

                row.Pending,

                row.Failed,

                row.Sent+row.Pending+row.Failed

            ])

        });

    }

    return sections;



}


// ==========================================
// 3. WEBSITE DETAIL TABLES
// ==========================================

function createReportDetailTable(section){

    const card=panel(section.title);

    card.classList.add(
        "report-detail-panel"
    );

    const container=E(
        "div","","report-detail-scroll"
    );

    const grid=E(
        "table","","report-detail-table"
    );

    const head=E("thead");
    const headerRow=E("tr");

    section.columns.forEach(label=>{

        headerRow.append(E("th",label));

    });

    head.append(headerRow);
    grid.append(head);

    const body=E("tbody");

    section.records.forEach(record=>{

        const row=E("tr");

        record.forEach(value=>{

            row.append(
                E("td",String(value))
            );

        });

        body.append(row);

    });

    if(!section.records.length){

        const row=E("tr");

        const empty=E(
            "td","No records available."
        );

        empty.colSpan=section.columns.length;

        row.append(empty);
        body.append(row);

    }

    grid.append(body);
    container.append(grid);
    card.append(container);

    card.append(

        E(
            "p",
            section.records.length+
                " records",
            "report-record-count"
        )

    );

    return card;

}


// ==========================================
// 4. DOWNLOAD PDF BUTTON
// ==========================================

function ensureReportDownloadButton(){

    const segment=$("reportSegment");

    if(!segment)return;

    let button=$("reportDownloadPDF");

    if(button)return button;

    const toolbar=E(
        "div","","report-top-toolbar"
    );

    segment.before(toolbar);

    toolbar.append(segment);

    button=E(
        "button","","report-pdf-button"
    );

    button.id="reportDownloadPDF";
    button.type="button";

    button.title="Download PDF";

    button.setAttribute(
        "aria-label","Download current report as PDF"
    );

    button.innerHTML=
        '<svg width="19" height="19" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3v12m-5-5 5 5 5-5M4 16v4a1 1 0 0 0 1 1h14a1 1 0 0 0 1-1v-4"/></svg>';

    button.append(
        E("span","Download PDF")
    );

    button.disabled=true;

    button.onclick=async()=>{

        if(button.disabled)return;

        const snapshot=currentReportSnapshot;

        if(!snapshot || snapshot.page!==PAGE){

            message(
                "Wait until the report has loaded.",
                true
            );

            return;

        }

        button.disabled=true;

        const original=button.innerHTML;

        button.replaceChildren(

            E("span","","button-spinner"),

            E("span","Generating...")

        );

        try{

            await downloadCurrentReport(snapshot);

            message(
                "PDF report downloaded successfully."
            );

        }catch(error){

            message(error.message,true);

        }finally{

            button.innerHTML=original;

            button.disabled=
                !currentReportSnapshot ||
                currentReportSnapshot.page!==PAGE;

        }

    };

    toolbar.append(button);

    return button;

}


// ==========================================
// 5. PDF GENERATION
// ==========================================

async function downloadCurrentReport(snapshot){

    // Capture the actual displayed report.

    const content=$("reportContent");

    if(!content ||
       snapshot.page!==PAGE ||
       content.getAttribute("aria-busy")==="true"){

        throw Error(
            "Report is still loading."
        );

    }

    const charts=[
        ...content.querySelectorAll(
            ".report-chart-grid .panel"
        )
    ];

    if(charts.length!==2){

        throw Error(
            "Report charts are unavailable."
        );

    }

    await preparePDFLibraries();

    const {jsPDF}=window.jspdf;

    const doc=new jsPDF({
        orientation:"portrait",
        unit:"mm",
        format:"a4"
    });

    const width=210;
    const height=297;
    const margin=16;

    const title=snapshot.page==="usage"
        ?"System Usage Report"
        :"Notification Delivery Report";

    const generated=new Date();

    const generatedText=
        generated.toLocaleString("en-GB",{
            timeZone:"Asia/Kuala_Lumpur"
        })+" (MYT)";

    let generatedBy="Authenticated administrator";

    try{

        const profile=await selfProfileApi();

        if(profile.FullName){

            generatedBy=profile.FullName;

        }

    }catch(error){

        // Do not expose authentication details.

    }

    let y=16;

    function drawHeader(){

        doc.setFillColor(36,43,67);

        doc.rect(
            0,0,width,7,"F"
        );

        doc.setFont(
            "helvetica","bold"
        );

        doc.setFontSize(18);

        doc.setTextColor(36,43,67);

        doc.text(
            "UniXStudy",
            margin,19
        );

        doc.setFontSize(10);

        doc.setTextColor(82,109,180);

        doc.text(
            "ADMINISTRATOR PORTAL",
            margin,25
        );

        doc.setDrawColor(224,229,239);

        doc.line(
            margin,30,width-margin,30
        );

    }

    drawHeader();

    // Add logo where available.

    try{

        const response=await fetch(
            "/static/images/unixstudy_logo_light.png"
        );

        if(response.ok){

            const blob=await response.blob();

            const data=await new Promise(
                (resolve,reject)=>{

                    const reader=new FileReader();

                    reader.onload=()=>resolve(
                        reader.result
                    );

                    reader.onerror=reject;

                    reader.readAsDataURL(blob);

                }
            );

            const properties=
                doc.getImageProperties(data);

            const factor=Math.min(
                24/properties.width,
                19/properties.height
            );

            const w=properties.width*factor;
            const h=properties.height*factor;

            doc.addImage(
                data,"PNG",
                width-margin-w,
                9,w,h
            );

        }

    }catch(error){

        // Brand text remains if logo is unavailable.

    }

    y=42;

    doc.setFont(
        "helvetica","bold"
    );

    doc.setFontSize(18);

    doc.setTextColor(36,43,67);

    doc.text(title,margin,y);

    y+=9;

    doc.setFont(
        "helvetica","normal"
    );

    doc.setFontSize(10);

    doc.setTextColor(100,112,135);

    doc.text(
        "Generated: "+generatedText,
        margin,y
    );

    y+=6;

    const authorLines=doc.splitTextToSize(
        "Generated by: "+generatedBy,
        width-margin*2
    );

    doc.text(
        authorLines,
        margin,y
    );

    y+=authorLines.length*5+4;

    if(snapshot.reportPeriod){

        doc.setFontSize(10);

        doc.text(
            reportPeriodLabel(snapshot.reportPeriod),
            margin,y
        );

        y+=10;

    }


    // Capture charts without including
    // sidebar, navigation or buttons.

    const images=[];

    for(const chartElement of charts){

        if(!chartElement.isConnected ||
           snapshot.page!==PAGE ||
           snapshot!==currentReportSnapshot){

            throw Error(
                "Report changed during export. Please try again."
            );

        }

        const canvas=await window.html2canvas(
            chartElement,
            {
                scale:3,
                backgroundColor:"#ffffff",
                logging:false,
                useCORS:false
            }
        );

        if(!canvas.width || !canvas.height){

            throw Error(
                "Unable to export chart."
            );

        }

        if(snapshot!==currentReportSnapshot ||
           snapshot.page!==PAGE){

            throw Error(
                "Report changed during export. Please try again."
            );

        }

        images.push(canvas);

    }

    
    

    const chartWidth=width-margin*2;

    const maxChartHeight=94;

    const chartGap=8;

    images.forEach((canvas,index)=>{

        const scale=Math.min(
            chartWidth/canvas.width,
            maxChartHeight/canvas.height
        );

        const w=canvas.width*scale;

        const h=canvas.height*scale;

        // Prevent charts from crossing
        // the page footer.

        if(y+h>height-24){

            doc.addPage();

            drawHeader();

            y=40;

        }

        // Centre each chart horizontally.

        const x=margin+(chartWidth-w)/2;

        doc.addImage(

            canvas.toDataURL("image/png"),

            "PNG",

            x,

            y,

            w,

            h

        );

        // Use actual image height instead
        // of reserving unnecessary whitespace.

        y+=h+chartGap;

    });

    y+=4;



    // Generate real paginated data tables.

    for(const section of snapshot.sections){

        if(y>height-55){

            doc.addPage();

            drawHeader();

            y=42;

        }

        doc.setFont(
            "helvetica","bold"
        );

        doc.setFontSize(12);

        doc.setTextColor(36,43,67);

        doc.text(section.title,margin,y);

        y+=5;

        const body=section.records.length
            ? section.records
            : [[
                "No records available",
                ...section.columns.slice(1)
                    .map(()=>"")
            ]];

        doc.autoTable({

            startY:y,

            head:[section.columns],

            body,

            theme:"grid",

            margin:{
                left:margin,
                right:margin,
                top:38,
                bottom:20
            },

            styles:{

                font:"helvetica",

                fontSize:10,

                cellPadding:2.5,

                textColor:[36,43,67],

                lineColor:[228,232,240],

                lineWidth:0.15,

                overflow:"linebreak"

            },

            headStyles:{

                fillColor:[82,109,180],

                textColor:[255,255,255],

                fontStyle:"bold"

            },

            alternateRowStyles:{

                fillColor:[247,249,252]

            },

            showHead:"everyPage",

            rowPageBreak:"avoid",

            willDrawPage:()=>{

                if(doc.internal.getCurrentPageInfo()
                    .pageNumber>1){

                    drawHeader();

                }

            }

        });

        y=doc.lastAutoTable.finalY+9;

    }


    // Footer and page numbers.

    const pages=doc.getNumberOfPages();

    for(let page=1;page<=pages;page++){

        doc.setPage(page);

        doc.setDrawColor(224,229,239);

        doc.line(
            margin,282,width-margin,282
        );

        doc.setFont(
            "helvetica","normal"
        );

        doc.setFontSize(8);

        doc.setTextColor(120,130,150);

        doc.text(

            "UniXStudy | Internal administrative report",

            margin,288

        );

        doc.text(

            "Page "+page+" of "+pages,

            width-margin,288,

            {align:"right"}

        );

    }

    const date=new Intl.DateTimeFormat(
        "en-CA",
        {
            timeZone:"Asia/Kuala_Lumpur",
            year:"numeric",
            month:"2-digit",
            day:"2-digit"
        }
    ).formatToParts(generated);

    const parts=Object.fromEntries(
        date.map(x=>[x.type,x.value])
    );

    const filenameDate=
        parts.year+"-"+parts.month+"-"+parts.day;

    const filename=snapshot.page==="usage"

        ? "UniXStudy_System_Usage_"

        : "UniXStudy_Notification_Delivery_";

    doc.save(
        filename+
        (
            snapshot.reportPeriod
                ?snapshot.reportPeriod.period+"_"+
                 snapshot.reportPeriod.start_date+"_to_"+
                 snapshot.reportPeriod.end_date
                :filenameDate
        )+".pdf"
    );

}


// ==========================================
// 6. CONNECT TO EXISTING REPORT RENDERERS
// ==========================================

const originalUsagePDFRenderer=
    renderUsageReport;

renderUsageReport=function(target,response){

    originalUsagePDFRenderer(
        target,response
    );

    const sections=reportDetailSections(
        "usage",response
    );

    const details=E(
        "div","","report-details-grid"
    );

    sections.forEach(section=>{

        details.append(
            createReportDetailTable(section)
        );

    });

    target.append(details);

    currentReportSnapshot={
        page:"usage",
        reportPeriod:response.report_period,
        sections
    };

    const button=ensureReportDownloadButton();

    if(button)button.disabled=false;

};


const originalDeliveryPDFRenderer=
    renderDeliveryReport;

renderDeliveryReport=function(target,response){

    originalDeliveryPDFRenderer(
        target,response
    );

    // Keep the existing template summary.
    // Append the selected time-period details.

    const sections=reportDetailSections(
        "delivery",response
    );

    sections.slice(1).forEach(section=>{

        target.append(
            createReportDetailTable(section)
        );

    });

    currentReportSnapshot={

        page:"delivery",

        reportPeriod:response.report_period,

        sections:reportDetailSections(
            "delivery",response
        )

    };

    const button=ensureReportDownloadButton();

    if(button)button.disabled=false;

};


// Keep the download button disabled
// while a new report is loading.

const originalPDFReportSkeleton=
    reportContentSkeleton;

reportContentSkeleton=function(target,page){

    currentReportSnapshot=null;

    const button=ensureReportDownloadButton();

    if(button)button.disabled=true;

    originalPDFReportSkeleton(
        target,page
    );

};


// REPORT_PDF_V1_END


// SVG_DELIVERY_DONUT_V1_START

deliveryDonut=function(records){

    const totals=deliveryTotals(records);

    const total=
        totals.Sent+
        totals.Pending+
        totals.Failed;

    const wrapper=E(
        "div","","delivery-donut-layout"
    );

    const namespace="http://www.w3.org/2000/svg";

    const svg=document.createElementNS(
        namespace,"svg"
    );

    svg.setAttribute("xmlns",namespace);
    svg.setAttribute("viewBox","0 0 200 200");
    svg.setAttribute("class","delivery-svg-donut");
    svg.setAttribute("role","img");

    svg.setAttribute(
        "aria-label",
        `Sent ${totals.Sent}, Pending ${totals.Pending}, Failed ${totals.Failed}`
    );

    function element(name,attributes){

        const node=document.createElementNS(
            namespace,name
        );

        Object.entries(attributes).forEach(
            ([key,value])=>{
                node.setAttribute(key,String(value));
            }
        );

        return node;

    }

    const radius=80;

    const circumference=2*Math.PI*radius;

    // Background ring.

    svg.append(
        element("circle",{
            cx:100,
            cy:100,
            r:radius,
            fill:"none",
            stroke:"#e8ecf3",
            "stroke-width":20
        })
    );

    let offset=0;

    // Draw actual notification status segments.

    if(total>0){

        Object.entries(totals).forEach(
            ([label,value])=>{

                if(value<=0)return;

                const length=
                    value/total*circumference;

                const segment=element("circle",{

                    cx:100,
                    cy:100,
                    r:radius,

                    fill:"none",

                    stroke:deliveryColors[label],

                    "stroke-width":20,

                    "stroke-dasharray":
                        `${length} ${circumference}`,

                    "stroke-dashoffset":-offset,

                    transform:"rotate(-90 100 100)"

                });

                const tooltip=element("title",{});

                tooltip.textContent=
                    `${label}: ${value} (${(value/total*100).toFixed(1)}%)`;

                segment.append(tooltip);

                svg.append(segment);

                offset+=length;

            }
        );

    }

    // Centre number.

    const number=element("text",{

        x:100,
        y:105,
        "text-anchor":"middle",
        "font-size":30,
        "font-weight":700,
        "font-family":"Arial, sans-serif",
        fill:"#242b43"

    });

    number.textContent=String(total);

    svg.append(number);

    const label=element("text",{

        x:100,
        y:129,
        "text-anchor":"middle",
        "font-size":11,
        "font-family":"Arial, sans-serif",
        fill:"#8190a8"

    });

    label.textContent="Notifications";

    svg.append(label);

    // Existing legend design.

    const legend=E(
        "div","","delivery-legend"
    );

    Object.entries(totals).forEach(
        ([label,value])=>{

            const row=E(
                "div","","delivery-legend-row"
            );

            const dot=E(
                "span","","delivery-legend-dot"
            );

            dot.style.background=
                deliveryColors[label];

            const percentage=total
                ?(value/total*100).toFixed(1)
                :"0.0";

            row.append(

                dot,

                E("span",label),

                E(
                    "strong",
                    `${value} (${percentage}%)`
                )

            );

            legend.append(row);

        }
    );

    wrapper.append(svg,legend);

    if(total===0){

        wrapper.append(
            E(
                "p",
                "No recorded notification deliveries.",
                "muted"
            )
        );

    }

    return wrapper;

};

// SVG_DELIVERY_DONUT_V1_END




(() => {

    const originalCourses = courses;

    let activeTab = "universities";
    let universityFilter = "";
    let selectedProgramme = null;

    let catalogueStatistics = null;
    let rememberedUniversity = "";
    let rememberedProgramme = null;

    
    let cataloguePage = 1;
    const cataloguePageSize = 10;
    let programmeData = null;

    
    let universities = [];
    let programmes = [];

    let panel = null;
    let tabs = null;
    let host = null;
    let generation = 0;

    const isCoursesPage = () =>
        location.pathname.replace(/\/$/, "") === "/admin/courses";

    const canWrite = () =>
        typeof readOnly !== "undefined" && !readOnly;

    const escapeHtml = value =>
        String(value ?? "").replace(
            /[&<>"']/g,
            ch => ({
                "&":"&amp;",
                "<":"&lt;",
                ">":"&gt;",
                '"':"&quot;",
                "'":"&#39;"
            })[ch]
        );

    const icons = {
        trash: '<path d="M3 6h18M8 6V3h8v3M5 6l1 15h12l1-15M10 10v7m4-7v7"/>',
        university: '<path d="M3 10h18L12 3 3 10Z"/><path d="M5 10v8m5-8v8m4-8v8m5-8v8M3 21h18"/>',
        programme: '<path d="m2 10 10-5 10 5-10 5-10-5Z"/><path d="M6 12v5c3 3 9 3 12 0v-5"/>',
        course: '<path d="M12 6v15M3 4h5c2 0 4 2 4 2s2-2 4-2h5v15h-5c-2 0-4 2-4 2s-2-2-4-2H3Z"/>',
        search: '<circle cx="11" cy="11" r="7"/><path d="m16 16 4 4"/>',
        edit: '<path d="m14 5 5 5M4 20l5-1L21 7l-5-5L4 14Z"/>',
        arrow: '<path d="m9 6 6 6-6 6"/>',
        plus: '<path d="M12 5v14M5 12h14"/>',
        close: '<path d="m6 6 12 12M18 6 6 18"/>',
        check: '<path d="m5 12 4 4L19 6"/>',
        alert: '<circle cx="12" cy="12" r="9"/><path d="M12 7v6m0 3v1"/>'
    };

    function icon(name, size=18){
        return `<svg width="${size}" height="${size}"
            viewBox="0 0 24 24"
            fill="none" stroke="currentColor"
            stroke-width="1.7"
            stroke-linecap="round"
            stroke-linejoin="round"
            aria-hidden="true">${icons[name] || ""}</svg>`;
    }

    async function requestCatalogue(
        resource,
        method="GET",
        payload=null,
        id=null
    ){

        let url = "/admin/ui/catalogue/" + resource;

        if(id !== null){
            url += "/" + encodeURIComponent(id);
        }

        const options = {
            method,
            credentials:"same-origin",
            headers:{
                "Accept":"application/json"
            }
        };

        if(payload !== null){
            options.headers["Content-Type"] = "application/json";
            options.body = JSON.stringify(payload);
        }

        const response = await fetch(url, options);

        let data;

        try{
            data = await response.json();
        }catch{
            throw new Error(
                "Server returned an invalid response."
            );
        }

        if(!response.ok){

            let detail = data.detail;

            if(Array.isArray(detail)){
                detail = detail.map(
                    x => x.msg
                ).join(". ");
            }

            throw new Error(
                detail || "Unable to complete the request."
            );
        }

        return data;
    }

    function notify(text, error=false){

        const old = document.querySelector(
            ".ux-catalogue-toast"
        );

        if(old) old.remove();

        const toast = document.createElement("div");

        toast.className =
            "ux-catalogue-toast " +
            (error ? "error" : "success");

        toast.setAttribute("role", error ? "alert" : "status");

        toast.innerHTML = `
            <span class="ux-toast-icon">
                ${icon(error?"alert":"check",22)}
            </span>
            <div>
                <strong>
                    ${error?"Unable to complete":"Success"}
                </strong>
                <div>${escapeHtml(text)}</div>
            </div>
            <button type="button" aria-label="Close">
                ${icon("close",16)}
            </button>
        `;

        toast.querySelector("button").onclick =
            () => toast.remove();

        document.body.appendChild(toast);

        setTimeout(() => toast.remove(), 4500);
    }

    function showSkeleton(){

        panel.innerHTML = `
            <div class="ux-cat-skeleton-toolbar">
                <div></div><div></div>
            </div>
            <div class="ux-cat-skeleton-table">
                ${Array.from({length:6},()=>`
                    <div class="ux-cat-skeleton-row">
                        <span></span>
                        <span></span>
                        <span></span>
                    </div>
                `).join("")}
            </div>
        `;
    }

    function updateTabs(){

        tabs.querySelectorAll("button").forEach(button => {

            const selected =
                button.dataset.tab === activeTab;

            button.classList.toggle(
                "selected", selected
            );

            button.setAttribute(
                "aria-selected", String(selected)
            );
        });

        tabs.dataset.selected = activeTab;

        const master = document.querySelector(".ux-master-link");

        if(master){

            master.classList.toggle(
                "selected",
                activeTab === "courses"
            );
        }
    }

    function setMasterVisibility(visible){

        if(!host) return;

        Array.from(host.children).forEach(child => {

            if(
                child === tabs ||
                child === panel ||
                child.id === "uxCatNavigation"
            ){
                return;
            }

            child.classList.toggle(
                "ux-cat-hidden",
                !visible
            );
        });

        panel.hidden = visible;
    }



    function scrollCatalogueTop(){

        if(!host) return;

        let element = host;

        while(element){

            const style =
                getComputedStyle(element);

            if(
                /auto|scroll/.test(style.overflowY)
            ){

                element.scrollTop = 0;
            }

            element = element.parentElement;
        }

        window.scrollTo(0,0);
    }


    async function switchTab(
        tab,
        resetFilter=true
    ){

        if(!isCoursesPage() || !panel){
            return;
        }

        if(tab === "programme-courses"){

            if(selectedProgramme ||
               rememberedProgramme){

                selectedProgramme =
                    selectedProgramme ||
                    rememberedProgramme;

                universityFilter = String(
                    selectedProgramme.UniversityID
                );

                await openProgrammeCourses();

                scrollCatalogueTop();

                return;
            }

            notify(
                "Select a programme to view its courses.",
                true
            );

            if(universityFilter ||
               rememberedUniversity){

                await switchTab(
                    "programmes",false
                );
            }

            return;
        }

        if(tab === "programmes"){

            universityFilter =
                universityFilter ||
                rememberedUniversity;

            if(!universityFilter){

                notify(
                    "Select a university first.",
                    true
                );

                return;
            }

            rememberedUniversity =
                universityFilter;
        }

        if(tab === "universities"){

            universityFilter = "";

        }

        activeTab = tab;

        cataloguePage = 1;

        const current = ++generation;

        updateTabs();

        if(tab === "courses"){

            setMasterVisibility(true);

            return;
        }

        setMasterVisibility(false);

        // Keep the existing page visible
        // while AJAX retrieves new data.

        try{

            const requests = [

                requestCatalogue("universities"),

                requestCatalogue("programmes")

            ];

            if(tab === "universities"){

                requests.push(
                    requestCatalogue("statistics")
                    .catch(error=>{

                        console.error(
                            "Catalogue statistics:",
                            error
                        );

                        return null;
                    })
                );
            }

            const result =
                await Promise.all(requests);

            if(
                current !== generation ||
                !isCoursesPage() ||
                !panel.isConnected
            ){
                return;
            }

            universities = result[0];
            programmes = result[1];

            if(tab === "universities"){

                catalogueStatistics = result[2];

            }

            if(
                !Array.isArray(universities) ||
                !Array.isArray(programmes)
            ){

                throw new Error(
                    "Unexpected catalogue data format."
                );
            }

            renderCatalogue();

            scrollCatalogueTop();

            setTimeout(
                prefetchCatalogueCourses,
                150
            );

        }catch(error){

            if(
                current !== generation ||
                !isCoursesPage()
            ){
                return;
            }

            panel.innerHTML = `

                <div class="ux-cat-card">

                    <h3>Unable to load catalogue</h3>

                    <p>
                        ${escapeHtml(error.message)}
                    </p>

                    <button class="ux-cat-primary"
                        id="uxCatRetry">

                        Try Again

                    </button>

                </div>

            `;

            panel.querySelector(
                "#uxCatRetry"
            ).onclick =
                ()=>switchTab(tab,false);

            notify(error.message,true);
        }
    }




    

    function academicDetailsCard(
        iconName,
        title,
        subtitle,
        count,
        singular
    ){

        const label = count === 1
            ? singular
            : singular + "s";

        return `

            <div class="ux-cat-card ux-unified-detail">

                <div class="ux-unified-detail-icon">

                    ${icon(iconName,26)}

                </div>

                <div class="ux-unified-detail-content">

                    <h2>${escapeHtml(title)}</h2>

                    <p>${escapeHtml(subtitle)}</p>

                    <span class="ux-unified-detail-count">

                        ${Number(count)} ${label}

                    </span>

                </div>

            </div>

        `;
    }


    const catalogueReadCache = new Map();

    const cataloguePendingReads = new Map();

    let catalogueCacheEpoch = 0;

    let catalogueRevalidateTicket = 0;

    const catalogueRawRequest = requestCatalogue;


    requestCatalogue = async function(
        resource,
        method="GET",
        payload=null,
        recordId=null
    ){

        const verb = String(method || "GET")
            .toUpperCase();

        if(verb !== "GET"){

            catalogueCacheEpoch++;

            catalogueReadCache.clear();

            cataloguePendingReads.clear();

            try{

                return await catalogueRawRequest(
                    resource,
                    method,
                    payload,
                    recordId
                );

            }finally{

                catalogueCacheEpoch++;

                catalogueReadCache.clear();

                cataloguePendingReads.clear();

            }
        }

        const key = JSON.stringify([
            resource,
            payload,
            recordId
        ]);

        const cached =
            catalogueReadCache.get(key);

        const epoch = catalogueCacheEpoch;

        function refresh(){

            if(cataloguePendingReads.has(key)){

                return cataloguePendingReads.get(key);
            }

            const pending = Promise.resolve()

                .then(()=>catalogueRawRequest(
                    resource,
                    method,
                    payload,
                    recordId
                ))

                .then(data=>{

                    if(epoch === catalogueCacheEpoch){

                        catalogueReadCache.set(key,{

                            data:data,
                            time:Date.now()

                        });
                    }

                    return data;

                })

                .finally(()=>{

                    if(
                        cataloguePendingReads.get(key)
                        === pending
                    ){

                        cataloguePendingReads.delete(key);
                    }

                });

            cataloguePendingReads.set(
                key,pending
            );

            return pending;
        }

        if(cached){

            if(Date.now()-cached.time > 30000){

                refresh().then(()=>{

                    if(
                        epoch !== catalogueCacheEpoch ||
                        !isCoursesPage()
                    ){
                        return;
                    }

                    scheduleCatalogueRefresh();

                }).catch(error=>{

                    console.warn(
                        "Catalogue refresh:",
                        error.message
                    );

                });

            }

            return cached.data;
        }

        return await refresh();
    };


    function scheduleCatalogueRefresh(){

        const ticket =
            ++catalogueRevalidateTicket;

        const current = generation;

        setTimeout(()=>{

            if(
                ticket !== catalogueRevalidateTicket ||
                current !== generation ||
                !isCoursesPage() ||
                !panel ||
                !panel.isConnected
            ){
                return;
            }

            // Do not reset an active search or form.

            if(document.querySelector("dialog[open]")){
                return;
            }

            const editingFilter = Array.from(
                panel.querySelectorAll(
                    "input,select"
                )
            ).some(element=>element.value);

            if(editingFilter){
                return;
            }

            if(activeTab==="programme-courses"){

                if(selectedProgramme){

                    openProgrammeCourses(true);

                }

            }else if(
                activeTab==="universities" ||
                activeTab==="programmes"
            ){

                switchTab(activeTab,false);

            }

        },150);

    }


    function prefetchCatalogueCourses(){

        if(!isCoursesPage()) return;

        const records =
            Array.isArray(programmes)
            ? programmes
            : [];

        // Limit background requests to avoid
        // overwhelming the backend.

        records.slice(0,3).forEach(row=>{

            requestCatalogue(

                "programme-courses",

                "GET",

                null,

                row.ProgrammeID

            ).catch(()=>{});

        });

    }


    let universitySearchIds = null;

    function renderCatalogue(){
        universitySearchIds = null;

        const isUniversity =
            activeTab === "universities";

        const singular =
            isUniversity ? "University" : "Programme";

        const selectedUniversity = universities.find(
            u => String(u.UniversityID) === universityFilter
        );

        panel.innerHTML = `

            

            ${isUniversity ? `

                <div class="ux-cat-stats ux-three-stats">

                    <div class="ux-cat-card ux-cat-stat">

                        <span class="ux-cat-stat-icon">
                            ${icon("university",22)}
                        </span>

                        <div>

                            <small>TOTAL UNIVERSITIES</small>

                            <strong>

                                ${
                                    catalogueStatistics
                                    ?.TotalUniversities
                                    ?? universities.length
                                }

                            </strong>

                        </div>

                    </div>

                    <div class="ux-cat-card ux-cat-stat">

                        <span class="ux-cat-stat-icon">
                            ${icon("programme",22)}
                        </span>

                        <div>

                            <small>TOTAL PROGRAMMES</small>

                            <strong>

                                ${
                                    catalogueStatistics
                                    ?.TotalProgrammes
                                    ?? programmes.length
                                }

                            </strong>

                        </div>

                    </div>

                    <div class="ux-cat-card ux-cat-stat">

                        <span class="ux-cat-stat-icon">
                            ${icon("course",22)}
                        </span>

                        <div>

                            <small>TOTAL COURSES</small>

                            <strong>

                                ${
                                    catalogueStatistics
                                    ?.TotalCourses
                                    ?? "&mdash;"
                                }

                            </strong>

                        </div>

                    </div>

                </div>

            ` : ""}




            ${selectedUniversity ? `

                

                <button type="button"
                    id="uxCatBack"
                    class="ux-cat-secondary ux-top-back ux-unified-back">

                    <span aria-hidden="true">&larr;</span>
                    Back to Universities

                </button>

                

                ${academicDetailsCard(

                    "university",

                    selectedUniversity.UniversityName,

                    "University",

                    programmes.filter(row=>

                        String(row.UniversityID) ===
                        String(selectedUniversity.UniversityID)

                    ).length,

                    "programme"

                )}

            ` : ""}

<div class="ux-cat-card ux-cat-toolbar">

                <div class="ux-cat-search">

                    ${icon("search")}

                    <input id="uxCatSearch" autocomplete="off" spellcheck="false" maxlength="160"
                        aria-label="Search catalogue"
                        placeholder="Search ${
                            isUniversity
                            ?"universities"
                            :"programmes"
                        }...">

                </div>

                ${!isUniversity && !universityFilter ? `
                    <select id="uxCatUniversityFilter"
                        aria-label="Filter university">

                        <option value="">
                            All Universities
                        </option>

                        ${universities.map(u=>`
                            <option value="${u.UniversityID}">
                                ${escapeHtml(u.UniversityName)}
                            </option>
                        `).join("")}

                    </select>
                ` : ""}

                <button class="ux-cat-secondary"
                    id="uxCatReset">
                    Reset
                </button>

                ${canWrite()?`
                    <button class="ux-cat-primary"
                        id="uxCatAdd">
                        ${icon("plus",17)}
                        Add ${singular}
                    </button>
                `:""}

            </div>

            <div class="ux-cat-card ux-cat-table-wrap">

                <table class="ux-cat-table">

                    <thead>
                        <tr>
                            ${isUniversity?`
                                <th>UNIVERSITY NAME</th>
                                <th>PROGRAMMES</th>
                            `:`
                                <th>PROGRAMME NAME</th>
                                ${!universityFilter?"<th>UNIVERSITY</th>":""}
                                <th>QUALIFICATION</th>
                            `}
                            <th>ACTIONS</th>
                        </tr>
                    </thead>

                    <tbody id="uxCatRows"></tbody>

                </table>

                <div id="uxCatCount"
                    class="ux-cat-count">
                </div>

            </div>
        `;

        const search =
            panel.querySelector("#uxCatSearch");

        const filter =
            panel.querySelector("#uxCatUniversityFilter");

        if(filter){

            filter.value = universityFilter;

            filter.onchange = () => {

                universityFilter = filter.value;

                renderRows();
            };
        }

        
        let searchTimer = null;
        let searchController = null;
        let searchTicket = 0;
        const searchGeneration = generation;

        function runCatalogueSearch(){
            clearTimeout(searchTimer);
            if(searchController) searchController.abort();
            const ticket = ++searchTicket;
            cataloguePage = 1;
            const keyword = search.value.trim();
            if(!isUniversity || !keyword){
                universitySearchIds = null;
                renderRows();
                return;
            }
            const isCurrent = () => ticket === searchTicket &&
                searchGeneration === generation && search.isConnected &&
                activeTab === "universities" && isCoursesPage();
            const count = panel.querySelector("#uxCatCount");
            if(count) count.textContent = "Searching universities...";
            searchTimer = setTimeout(async () => {
                if(!isCurrent()) return;
                const controller = new AbortController();
                searchController = controller;
                try{
                    const response = await fetch(
                        "/admin/ui/catalogue/university-search?" +
                        new URLSearchParams({q: keyword}),
                        {credentials:"same-origin", cache:"no-store",
                         headers:{Accept:"application/json"}, signal:controller.signal}
                    );
                    if(!response.ok) throw new Error("University search failed (" + response.status + ").");
                    const records = await response.json();
                    if(!Array.isArray(records)) throw new Error("Invalid university search response.");
                    if(!isCurrent()) return;
                    universitySearchIds = new Set(records.map(row => String(row.UniversityID)));
                    cataloguePage = 1;
                    renderRows();
                }catch(error){
                    if(error.name === "AbortError" || !isCurrent()) return;
                    universitySearchIds = new Set();
                    renderRows();
                    const status = panel.querySelector("#uxCatCount");
                    if(status) status.textContent = "Unable to search universities. Edit your search or reset to try again.";
                    console.warn("University search:", error);
                }
            }, 250);
        }

        search.oninput = runCatalogueSearch;
        panel.querySelector("#uxCatReset").onclick = () => {
            search.value = "";
            runCatalogueSearch();
        };

        const add = panel.querySelector("#uxCatAdd");

        if(add) add.onclick = () => openEditor();

        const back = panel.querySelector("#uxCatBack");

        if(back){

            back.onclick =
                () => switchTab("universities");
        }

        renderRows();
    }

    function renderRows(){

        const isUniversity =
            activeTab === "universities";

        const source = isUniversity
            ? universities
            : programmes;

        const keyword = panel
            .querySelector("#uxCatSearch")
            .value.trim().toLowerCase();

        const filtered = source.filter(row => {

            if(isUniversity && universitySearchIds !== null){
                return universitySearchIds.has(String(row.UniversityID));
            }
            if(
                !isUniversity &&
                universityFilter &&
                String(row.UniversityID) !== universityFilter
            ) return false;

            const values = isUniversity
                ? [row.UniversityName]
                : [
                    row.ProgrammeName,
                    row.UniversityName,
                    row.Qualification
                ];

            return values.some(value =>
                String(value || "")
                .toLowerCase()
                .includes(keyword)
            );
        });

        const tbody = panel.querySelector("#uxCatRows");

        cataloguePage = Math.min(
            cataloguePage,
            Math.max(1,Math.ceil(
                filtered.length/cataloguePageSize
            ))
        );

        const visibleRows = filtered.slice(

            (cataloguePage-1)*cataloguePageSize,

            cataloguePage*cataloguePageSize

        );

        tbody.innerHTML = visibleRows.length

            ? visibleRows.map(row=>{

                const id = isUniversity
                    ? row.UniversityID
                    : row.ProgrammeID;

                return `
                    <tr>

                        ${isUniversity?`

                            <td>
                                <div class="ux-cat-name">
                                    <span>
                                        ${icon("university",18)}
                                    </span>
                                    <button type="button"
        class="ux-hierarchy-link"
        data-university="${id}">
        ${escapeHtml(row.UniversityName)}
        </button>
                                </div>
                            </td>

                            <td>
                                <span class="ux-plain-count">
                                    ${Number(row.ProgrammeCount || 0)}
                                </span>
                            </td>

                        `:`

                            <td>
                                <div class="ux-cat-name">
                                    <span>
                                        ${icon("programme",18)}
                                    </span>
                                    <button type="button"
        class="ux-hierarchy-link"
        data-programme="${id}">
        ${escapeHtml(row.ProgrammeName)}
        </button>
                                </div>
                            </td>

                            ${!universityFilter?`
                            <td>
                                ${escapeHtml(row.UniversityName)}
                            </td>
                            `:""}

                            <td>
                                ${escapeHtml(row.Qualification)}
                            </td>

                        `}

                        <td>
                            <div class="ux-cat-actions">

                                ${canWrite()?`
                                    <button
                                        class="ux-cat-secondary"
                                        data-edit="${id}">
                                        ${icon("edit",14)}
                                        Edit
                                    </button>
                                `:""}

                                ${canWrite()?`
                                    <button type="button"
                                        class="ux-cat-delete"
                                        data-cat-delete="${id}">
                                        ${icon("trash",14)}
                                        Delete
                                    </button>
                                `:""}

                                ${isUniversity?`
                                    <button
                                        class="ux-cat-view"
                                        data-university="${id}">
                                        View Programmes
                                        ${icon("arrow",15)}
                                    </button>
                                `:""}

                                ${!isUniversity ? `
        <button type="button"
            class="ux-cat-view"
            data-programme="${id}">
            View Courses
            ${icon("arrow",15)}
        </button>
    ` : ""}

                            </div>
                        </td>
                    </tr>
                `;
            }).join("")

            : `<tr>
                <td colspan="${isUniversity?3:(universityFilter?3:4)}"
                    class="ux-cat-empty">
                    No matching records found.
                </td>
               </tr>`;

        tbody.querySelectorAll("[data-cat-delete]")
        .forEach(button=>{

            button.onclick=()=>{

                const row=source.find(item=>

                    String(
                        isUniversity
                        ? item.UniversityID
                        : item.ProgrammeID
                    ) === button.dataset.catDelete

                );

                if(row){
                    deleteCatalogueRecord(
                        row,isUniversity
                    );
                }
            };
        });

        tbody.querySelectorAll("[data-edit]")
        .forEach(button=>{

            button.onclick = () => {

                const row = source.find(item =>
                    String(
                        isUniversity
                        ? item.UniversityID
                        : item.ProgrammeID
                    ) === button.dataset.edit
                );

                if(row) openEditor(row);
            };
        });

        tbody.querySelectorAll("[data-university]")
        .forEach(button=>{

            button.onclick = () => {

                universityFilter =
                    button.dataset.university;

                if(
                    rememberedUniversity !==
                    universityFilter
                ){

                    selectedProgramme = null;

                    rememberedProgramme = null;
                }

                rememberedUniversity =
                    universityFilter;

                switchTab("programmes", false);
            };
        });

        tbody.querySelectorAll("[data-programme]")
    .forEach(button => {

        button.onclick = () => {

            selectedProgramme = programmes.find(
                p => String(p.ProgrammeID) ===
                    button.dataset.programme
            );

            if(selectedProgramme){

                rememberedProgramme =
                    selectedProgramme;

                rememberedUniversity = String(
                    selectedProgramme.UniversityID
                );

                openProgrammeCourses();
            }
        };
    });

    panel.querySelector("#uxCatCount").textContent =
            `Showing ${filtered.length} of ${source.length} records`;

        renderCataloguePagination(
            "#uxCatCount",
            filtered.length,
            renderRows
        );
    }

    function openEditor(record=null){

        if(!canWrite()) return;

        const isUniversity =
            activeTab === "universities";

        const resource = isUniversity
            ? "universities" : "programmes";

        const singular = isUniversity
            ? "University" : "Programme";

        const editing = record !== null;

        const id = editing
            ? (
                isUniversity
                ? record.UniversityID
                : record.ProgrammeID
            )
            : null;

        const dialog = document.createElement("dialog");

        dialog.className = "ux-cat-modal";

        dialog.innerHTML = `
            <form novalidate>

                <div class="ux-cat-modal-header">
                    <h2>
                        ${editing?"Edit":"Add"} ${singular}
                    </h2>

                    <button type="button"
                        data-cancel
                        class="ux-cat-close"
                        aria-label="Close">
                        ${icon("close",20)}
                    </button>
                </div>

                <p>
                    ${editing
                    ?"Update the existing record."
                    :"Create a new academic catalogue record."}
                </p>

                ${isUniversity?`

                    <label for="uxCatName">
                        University Name
                    </label>

                    <input id="uxCatName"
                        maxlength="250"
                        value="${escapeHtml(
                            record?.UniversityName || ""
                        )}"
                        required>

                `:`

                    <label for="uxCatUniversity">
                        University
                    </label>

                    <select id="uxCatUniversity"
                        ${editing?"disabled":""} required>

                        <option value="">
                            Select University
                        </option>

                        ${universities.map(u=>`
                            <option value="${u.UniversityID}">
                                ${escapeHtml(u.UniversityName)}
                            </option>
                        `).join("")}

                    </select>

                    <label for="uxCatQualification">
                        Qualification
                    </label>

                    <input id="uxCatQualification"
                        maxlength="100"
                        placeholder="e.g. Bachelor"
                        value="${escapeHtml(
                            record?.Qualification || ""
                        )}" required>

                    <label for="uxCatName">
                        Programme Name
                    </label>

                    <input id="uxCatName"
                        maxlength="250"
                        value="${escapeHtml(
                            record?.ProgrammeName || ""
                        )}" required>

                `}

                <div id="uxCatFormError"
                    role="alert"
                    class="ux-cat-form-error">
                </div>

                <div class="ux-cat-modal-actions">

                    <button type="button"
                        data-cancel
                        class="ux-cat-secondary">
                        Cancel
                    </button>

                    <button type="submit"
                        class="ux-cat-primary">
                        ${editing?"Save Changes":"Add "+singular}
                    </button>

                </div>

            </form>
        `;

        document.body.appendChild(dialog);

        if(!isUniversity){

            dialog.querySelector(
                "#uxCatUniversity"
            ).value = String(
                record?.UniversityID ||
                universityFilter ||
                ""
            );
        }

        let saving = false;

        dialog.querySelectorAll("[data-cancel]")
        .forEach(button=>{

            button.onclick = () => {
                if(!saving) dialog.close();
            };
        });

        dialog.addEventListener("cancel",event=>{
            if(saving) event.preventDefault();
        });

        dialog.addEventListener(
            "close",
            ()=>dialog.remove(),
            {once:true}
        );

        const form = dialog.querySelector("form");

        form.onsubmit = async event => {

            event.preventDefault();

            if(saving) return;

            const errorBox = dialog.querySelector(
                "#uxCatFormError"
            );

            errorBox.textContent = "";

            const name = dialog.querySelector(
                "#uxCatName"
            ).value.trim();

            if(name.length < 2){

                errorBox.textContent =
                    `Enter a valid ${singular.toLowerCase()} name.`;

                return;
            }

            let payload;

            if(isUniversity){

                payload = {
                    UniversityName:name
                };

            }else{

                const uid = Number(
                    dialog.querySelector(
                        "#uxCatUniversity"
                    ).value
                );

                const qualification = dialog.querySelector(
                    "#uxCatQualification"
                ).value.trim();

                if(!uid || !qualification){

                    errorBox.textContent =
                        "Select a university and enter a qualification.";

                    return;
                }

                payload = {
                    UniversityID:uid,
                    Qualification:qualification,
                    ProgrammeName:name
                };
            }

            const submit = form.querySelector(
                "[type=submit]"
            );

            const originalText = submit.textContent;

            saving = true;

            submit.disabled = true;

            submit.innerHTML =
                '<span class="ux-cat-spinner"></span> Saving...';

            try{

                const response = await requestCatalogue(
                    resource,
                    editing?"PATCH":"POST",
                    payload,
                    id
                );

                saving = false;

                dialog.close();

                notify(
                    response.message ||
                    "Changes saved successfully."
                );

                if(isCoursesPage()){
                    await switchTab(activeTab,false);
                }

            }catch(error){

                errorBox.textContent = error.message;

                saving = false;

                submit.disabled = false;

                submit.textContent = originalText;
            }
        };

        dialog.showModal();
    }



    async function openProgrammeCourses(
        preservePage=false
    ){

        if(!selectedProgramme || !isCoursesPage()){
            return;
        }

        activeTab = "programme-courses";

        if(preservePage !== true){
            cataloguePage = 1;
        }

        const current = ++generation;

        updateTabs();

        setMasterVisibility(false);

        // Keep the existing page visible
        // while AJAX retrieves new data.

        try{

            const data = await requestCatalogue(
                "programme-courses",
                "GET",
                null,
                selectedProgramme.ProgrammeID
            );

            if(
                current !== generation ||
                !isCoursesPage() ||
                !panel.isConnected
            ){
                return;
            }

            programmeData = data;

            rememberedProgramme =
                selectedProgramme;

            rememberedUniversity = String(
                selectedProgramme.UniversityID
            );

            renderProgrammeCourses();

            if(preservePage !== true){
                scrollCatalogueTop();
            }

        }catch(error){

            if(current !== generation) return;

            panel.innerHTML = `
                <div class="ux-cat-card">
                    <h3>Unable to load courses</h3>
                    <p>${escapeHtml(error.message)}</p>
                    <button class="ux-cat-primary"
                        id="uxProgrammeRetry">
                        Try Again
                    </button>
                    <button class="ux-cat-secondary"
                        id="uxProgrammeBack">
                        Back to Programmes
                    </button>
                </div>
            `;

            panel.querySelector(
                "#uxProgrammeRetry"
            ).onclick = openProgrammeCourses;

            panel.querySelector(
                "#uxProgrammeBack"
            ).onclick = backToProgrammes;

            notify(error.message,true);
        }
    }


    function backToProgrammes(){

        universityFilter = String(
            selectedProgramme.UniversityID
        );

        switchTab("programmes",false);
    }



    function renderProgrammeCourses(){

        const programme = selectedProgramme;

        const rows = programmeData.assignments || [];

        const university = universities.find(
            u => String(u.UniversityID) ===
                String(programme.UniversityID)
        );

        panel.innerHTML = `

            <button class="ux-cat-secondary ux-top-back ux-unified-back"
                id="uxProgrammeTopBack">

                <span aria-hidden="true">&larr;</span>
                Back to Programmes

            </button>

            

            ${academicDetailsCard(

                "programme",

                programme.ProgrammeName,

                programme.Qualification,

                rows.length,

                "course"

            )}

<div class="ux-cat-card ux-cat-toolbar">

                <div class="ux-cat-search">

                    ${icon("search")}

                    <input id="uxProgrammeSearch"
                        placeholder="Search course name..."
                        aria-label="Search courses">

                </div>

                <select id="uxProgrammeType">

                    <option value="">All Types</option>
                    <option value="Core">Core</option>
                    <option value="Elective">Elective</option>

                    <option value="unspecified">
                        Not Specified
                    </option>

                </select>

                <select id="uxProgrammeStatus">

                    <option value="">All Status</option>
                    <option value="active">Active</option>
                    <option value="archived">Archived</option>

                </select>

                <button class="ux-cat-secondary"
                    id="uxProgrammeReset">
                    Reset
                </button>

                ${canWrite()?`

                    <button class="ux-cat-primary"
                        id="uxAssignCourse">

                        ${icon("plus",17)}
                        Add Course

                    </button>

                `:""}

            </div>

            <div class="ux-cat-card ux-cat-table-wrap">

                <table class="ux-cat-table">

                    <thead>

                        <tr>

                            <th>COURSE NAME</th>
                            <th>CREDITS</th>
                            <th>TYPE</th>
                            <th>STATUS</th>
                            <th>ACTIONS</th>

                        </tr>

                    </thead>

                    <tbody id="uxProgrammeRows"></tbody>

                </table>

                <div class="ux-cat-count"
                    id="uxProgrammeCount">
                </div>

            </div>

            <button class="ux-cat-secondary"
                id="uxProgrammeBackButton">

                Back to Programmes

            </button>

        `;

        

        

        panel.querySelector(
            "#uxProgrammeBackButton"
        ).onclick = backToProgrammes;

        panel.querySelector(
            "#uxProgrammeTopBack"
        ).onclick = backToProgrammes;

        panel.querySelector(
            "#uxProgrammeSearch"
        ).oninput = ()=>{

        cataloguePage=1;

        renderProgrammeRows();
    };

        panel.querySelector(
            "#uxProgrammeType"
        ).onchange = ()=>{

        cataloguePage=1;

        renderProgrammeRows();
    };

        panel.querySelector(
            "#uxProgrammeStatus"
        ).onchange = ()=>{

        cataloguePage=1;

        renderProgrammeRows();
    };

        panel.querySelector(
            "#uxProgrammeReset"
        ).onclick = renderProgrammeCourses;

        const assign = panel.querySelector(
            "#uxAssignCourse"
        );

        if(assign){
            assign.onclick = openAssignCourse;
        }

        renderProgrammeRows();
    }


    function renderProgrammeRows(){

        const all = programmeData.assignments || [];

        const keyword = panel.querySelector(
            "#uxProgrammeSearch"
        ).value.trim().toLowerCase();

        const type = panel.querySelector(
            "#uxProgrammeType"
        ).value;

        const status = panel.querySelector(
            "#uxProgrammeStatus"
        ).value;

        const rows = all.filter(row => {

            const name = (
                row.CourseName
            ).toLowerCase();

            const courseType =
                row.CourseType || "unspecified";

            return name.includes(keyword)

                && (!type || courseType === type)

                && (
                    !status ||
                    status === (
                        row.Trash ? "archived" : "active"
                    )
                );

        });

        const body = panel.querySelector(
            "#uxProgrammeRows"
        );

        cataloguePage = Math.min(
            cataloguePage,
            Math.max(1,Math.ceil(
                rows.length/cataloguePageSize
            ))
        );

        const visibleRows=rows.slice(

            (cataloguePage-1)*cataloguePageSize,

            cataloguePage*cataloguePageSize

        );

        body.innerHTML = visibleRows.length

            ? visibleRows.map(row=>`

                <tr>

                    <td>
                        ${escapeHtml(row.CourseName)}
                    </td>

                    <td>
                        ${Number(row.CreditHours)}
                    </td>

                    <td>

                        <span class="ux-cat-count-badge">

                            ${escapeHtml(
                                row.CourseType ||
                                "Not Specified"
                            )}

                        </span>

                    </td>

                    <td>

                        <span class="${
                            row.Trash
                            ?"ux-course-archived"
                            :"ux-course-active"
                        }">

                            ${row.Trash
                                ?"Archived"
                                :"Active"}

                        </span>

                    </td>

                    <td>

                        ${canWrite()?`

                            <div class="ux-cat-actions">

                            <button type="button"
                                class="ux-cat-secondary"
                                data-course-edit="${row.ProgrammeCourseID}">
                                ${icon("edit",14)}
                                Edit
                            </button>

                            <button
                                class="ux-remove-course"
                                data-remove="${
                                    row.ProgrammeCourseID
                                }">

                                Delete

                            </button>

                            </div>

                        `:"View only"}

                    </td>

                </tr>

            `).join("")

            : `<tr>

                <td colspan="5">

                    <div class="ux-programme-empty">

                        ${icon("course",36)}

                        <h3>

                            ${all.length
                                ?"No matching courses"
                                :"No courses available yet"}

                        </h3>

                        <p>

                            ${all.length
                                ?"Try a different search or filter."
                                :"Add courses to this programme."}

                        </p>

                    </div>

                </td>

            </tr>`;

        body.querySelectorAll("[data-course-edit]")
        .forEach(button=>{

            button.onclick=()=>{

                const row=all.find(item=>

                    String(item.ProgrammeCourseID) ===
                    button.dataset.courseEdit

                );

                if(row){
                    editProgrammeCourse(row);
                }
            };
        });

        body.querySelectorAll("[data-remove]")
        .forEach(button => {

            button.onclick = () => {

                const row = all.find(item =>
                    String(item.ProgrammeCourseID)
                    === button.dataset.remove
                );

                if(row){
                    confirmRemoveCourse(row);
                }
            };
        });

        panel.querySelector(
            "#uxProgrammeCount"
        ).textContent =
            `Showing ${rows.length} of ${all.length} courses`;

        renderCataloguePagination(
            "#uxProgrammeCount",
            rows.length,
            renderProgrammeRows
        );
    }





    function openAssignCourse(){

        openDirectCourseEditor(null);

    }


    function openDirectCourseEditor(record=null){

        if(!canWrite()) return;

        const editing = record !== null;

        const programmeId =
            selectedProgramme.ProgrammeID;

        const dialog =
            document.createElement("dialog");

        dialog.className =
            "ux-cat-modal ux-direct-course-modal";

        dialog.innerHTML = `

            <form novalidate>

                <div class="ux-cat-modal-header">

                    <h2>
                        ${editing?"Edit Course":"Add Course"}
                    </h2>

                    <button type="button"
                        class="ux-cat-close"
                        data-cancel
                        aria-label="Close">

                        ${icon("close",20)}

                    </button>

                </div>

                <p class="ux-direct-programme">

                    ${escapeHtml(
                        selectedProgramme.ProgrammeName
                    )}

                </p>

                <label for="uxDirectName">
                    Course Name
                    <span class="ux-required">*</span>
                </label>

                <input id="uxDirectName"
                    maxlength="250"
                    autocomplete="off"
                    placeholder="Enter course name"
                    value="${escapeHtml(
                        record?.CourseName || ""
                    )}">

                <div class="ux-direct-error"
                    id="uxNameError">
                </div>

                <label for="uxDirectCredits">
                    Credit Hours
                    <span class="ux-required">*</span>
                </label>

                <input id="uxDirectCredits"
                    type="number"
                    inputmode="numeric"
                    min="1"
                    max="30"
                    step="1"
                    placeholder="Enter credit hours"
                    value="${escapeHtml(
                        record?.CreditHours ?? ""
                    )}">

                <div class="ux-direct-error"
                    id="uxCreditsError">
                </div>

                <label for="uxDirectType">
                    Course Type (Optional)
                </label>

                <select id="uxDirectType">

                    <option value="">
                        Not Specified
                    </option>

                    <option value="Core">
                        Core
                    </option>

                    <option value="Elective">
                        Elective
                    </option>


                </select>

                <div id="uxDirectFormError"
                    class="ux-cat-form-error"
                    role="alert">
                </div>

                <div class="ux-cat-modal-actions">

                    <button type="button"
                        data-cancel
                        class="ux-cat-secondary">

                        Cancel

                    </button>

                    <button type="submit"
                        class="ux-cat-primary">

                        ${editing
                            ?"Save Changes"
                            :"Add Course"}

                    </button>

                </div>

            </form>

        `;

        document.body.appendChild(dialog);

        const nameInput =
            dialog.querySelector("#uxDirectName");

        const creditsInput =
            dialog.querySelector("#uxDirectCredits");

        const typeInput =
            dialog.querySelector("#uxDirectType");

        typeInput.value =
            record?.CourseType || "";

        function fieldError(input,id,message){

            dialog.querySelector(
                "#"+id
            ).textContent = message;

            input.classList.toggle(
                "ux-invalid-field",
                Boolean(message)
            );

            input.setAttribute(
                "aria-invalid",
                String(Boolean(message))
            );
        }

        [
            [nameInput,"uxNameError"],
            [creditsInput,"uxCreditsError"]

        ].forEach(([input,id])=>{

            input.addEventListener(
                "input",
                ()=>fieldError(input,id,"")
            );
        });

        bindHierarchyDialog(dialog);

        dialog.querySelector("form").onsubmit =
            async event=>{

                event.preventDefault();

                if(dialog.dataset.saving==="true"){
                    return;
                }

                const name =
                    nameInput.value.trim();

                const credits =
                    Number(creditsInput.value);

                let valid = true;

                const nameError = !name
                    ? "Course name is required."
                    : "";

                fieldError(
                    nameInput,
                    "uxNameError",
                    nameError
                );

                if(nameError) valid=false;

                const creditError =

                    !creditsInput.value ||
                    !Number.isInteger(credits) ||
                    credits<1 ||
                    credits>30

                    ? "Enter a whole number from 1 to 30."

                    : "";

                fieldError(
                    creditsInput,
                    "uxCreditsError",
                    creditError
                );

                if(creditError) valid=false;

                if(!valid){

                    dialog.querySelector(
                        ".ux-invalid-field"
                    )?.focus();

                    return;
                }

                const payload = {

                    ProgrammeID:programmeId,

                    CourseName:name,

                    CreditHours:credits,

                    CourseType:
                        typeInput.value || null

                };

                await saveHierarchyDialog(

                    dialog,

                    ()=>requestCatalogue(

                        "direct-courses",

                        editing?"PATCH":"POST",

                        payload,

                        editing
                            ?record.ProgrammeCourseID
                            :null

                    ),

                    "uxDirectFormError"

                );
            };

        dialog.showModal();

        nameInput.focus();
    }



    function bindHierarchyDialog(dialog){

        dialog.querySelectorAll("[data-cancel]")
        .forEach(button=>{

            button.onclick=()=>{

                if(dialog.dataset.saving!=="true"){
                    dialog.close();
                }
            };
        });

        dialog.addEventListener("cancel",event=>{

            if(dialog.dataset.saving==="true"){
                event.preventDefault();
            }
        });

        dialog.addEventListener(
            "close",
            ()=>dialog.remove(),
            {once:true}
        );
    }


    async function saveHierarchyDialog(
        dialog,
        operation,
        errorId
    ){

        if(dialog.dataset.saving==="true"){
            return;
        }

        const button = dialog.querySelector(
            "[type=submit]"
        );

        const original = button.innerHTML;

        const errorBox = dialog.querySelector(
            "#"+errorId
        );

        errorBox.textContent="";

        dialog.dataset.saving="true";

        button.disabled=true;

        button.innerHTML=
            '<span class="ux-cat-spinner"></span> Processing...';

        try{

            const result = await operation();

            dialog.dataset.saving="false";

            dialog.close();

            notify(
                result.message ||
                "Changes saved successfully."
            );

            await openProgrammeCourses(true);

        }catch(error){

            errorBox.textContent=error.message;

            dialog.dataset.saving="false";

            button.disabled=false;

            button.innerHTML=original;
        }
    }


    function confirmRemoveCourse(row){

        if(!canWrite()) return;

        const programmeId =
            selectedProgramme.ProgrammeID;

        const dialog = document.createElement("dialog");

        dialog.className="ux-cat-modal";

        dialog.innerHTML=`

            <form>

                <div class="ux-remove-icon">
                    ${icon("alert",30)}
                </div>

                <h2>Remove Course?</h2>

                <p>
                    Remove <strong>
                        ${escapeHtml(row.CourseName)}
                    </strong> from this programme?
                </p>

                <p>
                    The master course and existing student
                    enrolments will not be deleted.
                </p>

                <div id="uxRemoveError"
                    class="ux-cat-form-error">
                </div>

                <div class="ux-cat-modal-actions">

                    <button type="button"
                        data-cancel
                        class="ux-cat-secondary">
                        Cancel
                    </button>

                    <button type="submit"
                        class="ux-remove-confirm">
                        Remove Course
                    </button>

                </div>

            </form>

        `;

        document.body.appendChild(dialog);

        bindHierarchyDialog(dialog);

        dialog.querySelector("form").onsubmit =
            async event=>{

                event.preventDefault();

                await saveHierarchyDialog(

                    dialog,

                    ()=>requestCatalogue(
                        "programme-courses",
                        "PATCH",
                        {ProgrammeID:programmeId},
                        row.ProgrammeCourseID
                    ),

                    "uxRemoveError"

                );
            };

        dialog.showModal();
    }




    function renderCataloguePagination(
        selector,total,render
    ){

        const footer=panel.querySelector(selector);

        if(!footer) return;

        const pages=Math.max(
            1,Math.ceil(total/cataloguePageSize)
        );

        const start=total
            ? (cataloguePage-1)*cataloguePageSize+1
            : 0;

        const end=Math.min(
            cataloguePage*cataloguePageSize,total
        );

        const numbers=[];

        for(let page=1;page<=pages;page++){

            if(
                page===1 ||
                page===pages ||
                Math.abs(page-cataloguePage)<=1
            ){
                numbers.push(page);
            }else if(numbers.at(-1)!=="..."){
                numbers.push("...");
            }
        }

        footer.innerHTML=`

            <span>
                Showing ${start}-${end} of ${total} records
            </span>

            <div class="ux-pagination">

                <button
                    type="button"
                    data-page="${cataloguePage-1}"
                    aria-label="Previous page"
                    ${cataloguePage===1?"disabled":""}>
                    &lsaquo;
                </button>

                ${numbers.map(page=>

                    page==="..."
                    ? '<span>...</span>'
                    : `<button type="button"
                        data-page="${page}"
                        class="${page===cataloguePage
                            ?"selected":""}"
                        ${page===cataloguePage
                            ?'aria-current="page"':""}>
                        ${page}
                    </button>`

                ).join("")}

                <button type="button"
                    data-page="${cataloguePage+1}"
                    aria-label="Next page"
                    ${cataloguePage===pages?"disabled":""}>
                    &rsaquo;
                </button>

            </div>

        `;

        footer.querySelectorAll("[data-page]")
        .forEach(button=>{

            button.onclick=()=>{

                const page=Number(button.dataset.page);

                if(page<1 || page>pages) return;

                cataloguePage=page;

                render();
            };
        });
    }


    function deleteCatalogueRecord(
        record,isUniversity
    ){

        if(!canWrite()) return;

        const singular=isUniversity
            ?"University":"Programme";

        const name=isUniversity
            ?record.UniversityName
            :record.ProgrammeName;

        const id=isUniversity
            ?record.UniversityID
            :record.ProgrammeID;

        const resource=isUniversity
            ?"university-delete"
            :"programme-delete";

        const dialog=document.createElement("dialog");

        dialog.className="ux-cat-modal";

        dialog.innerHTML=`

            <form>

                <div class="ux-remove-icon">
                    ${icon("trash",25)}
                </div>

                <h2>Delete ${singular}?</h2>

                <p>
                    Are you sure you want to delete
                    <strong>${escapeHtml(name)}</strong>?
                </p>

                <p>
                    Records with related academic data
                    cannot be deleted.
                </p>

                <div id="uxDeleteError"
                    class="ux-cat-form-error"
                    role="alert">
                </div>

                <div class="ux-cat-modal-actions">

                    <button type="button"
                        data-cancel
                        class="ux-cat-secondary">
                        Cancel
                    </button>

                    <button type="submit"
                        class="ux-remove-confirm">
                        Delete ${singular}
                    </button>

                </div>

            </form>

        `;

        document.body.appendChild(dialog);

        bindHierarchyDialog(dialog);

        dialog.querySelector("form").onsubmit=
            async event=>{

                event.preventDefault();

                const submit=dialog.querySelector(
                    "[type=submit]"
                );

                if(submit.disabled) return;

                submit.disabled=true;

                dialog.dataset.saving="true";

                submit.textContent="Deleting...";

                try{

                    const result=await requestCatalogue(

                        resource,
                        "PATCH",
                        {Confirm:true},
                        id

                    );

                    dialog.dataset.saving="false";

                    dialog.close();

                    notify(result.message);

                    await switchTab(activeTab,false);

                }catch(error){

                    dialog.querySelector(
                        "#uxDeleteError"
                    ).textContent=error.message;

                    submit.disabled=false;

                    dialog.dataset.saving="false";

                    submit.textContent=
                        "Delete "+singular;
                }
            };

        dialog.showModal();
    }



    function editProgrammeCourse(row){

        openDirectCourseEditor(row);

    }



    function mountCatalogue(){

        if(!isCoursesPage()) return;

        const heading = Array.from(
            document.querySelectorAll("h1,h2,h3")
        ).find(element =>
            element.textContent.trim() === "Courses"
        );

        const table = Array.from(
            document.querySelectorAll("table")
        ).find(element =>
            element.textContent.toUpperCase()
            .includes("COURSE NAME")
        );

        if(!heading || !table) return;

        host = heading.parentElement;

        while(host && !host.contains(table)){
            host = host.parentElement;
        }

        if(
            !host ||
            host === document.body ||
            host === document.documentElement
        ){
            return;
        }

        if(host.querySelector("#uxCatalogueTabs")){
            return;
        }

        tabs = document.createElement("div");

        tabs.id = "uxCatalogueTabs";

        tabs.className = "ux-cat-tabs";

        tabs.setAttribute("role","tablist");

        tabs.innerHTML = [

            ["universities","university","Universities"],
        ["programmes","programme","Programmes"],

            

            ["programme-courses","course","Courses"]

        ].map(([key,symbol,label])=>`

            <button type="button"
                role="tab"
                data-tab="${key}">
                ${icon(symbol,18)}
                ${label}
            </button>

        `).join("");

        panel = document.createElement("section");

        panel.id = "uxCataloguePanel";

        panel.className = "ux-cat-panel";

        const navigation = document.createElement("div");

        navigation.className = "ux-cat-navigation";

        navigation.id = "uxCatNavigation";

        const masterButton = document.createElement("button");

        masterButton.type = "button";

        masterButton.className = "ux-cat-secondary ux-master-link";

        masterButton.innerHTML =
            icon("course",17) + " Master Catalogue";

        masterButton.onclick = () => switchTab("courses");

        navigation.append(tabs);

        host.prepend(panel);

        host.prepend(navigation);

        tabs.querySelectorAll("button")
        .forEach(button=>{

            button.onclick =
                () => switchTab(button.dataset.tab);
        });

        if(
            activeTab === "programme-courses" &&
            selectedProgramme
        ){
            openProgrammeCourses();
        }else{
            switchTab(activeTab,false);
        }
    }

    courses = async function(...args){

        const result = await originalCourses.apply(
            this,args
        );

        mountCatalogue();

        return result;
    };

    function reconcile(){

        if(!isCoursesPage()){

            generation++;

            document.querySelectorAll(".ux-cat-hidden")
            .forEach(element=>
                element.classList.remove("ux-cat-hidden")
            );

            document.querySelectorAll(
                "#uxCatNavigation,#uxCatalogueTabs,#uxCataloguePanel"
            ).forEach(element=>element.remove());

            panel = null;
            tabs = null;
            host = null;

            return;
        }

        if(
            !document.querySelector("#uxCatalogueTabs")
        ){
            mountCatalogue();
        }
    }

    let scheduled = false;

    new MutationObserver(()=>{

        if(scheduled) return;

        scheduled = true;

        requestAnimationFrame(()=>{

            scheduled = false;

            reconcile();
        });

    }).observe(document.body,{
        childList:true,
        subtree:true
    });

    reconcile();

})();



