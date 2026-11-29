

(()=>{

    "use strict";

    const icons={

        logout:`
            <svg width="24" height="24"
                viewBox="0 0 24 24"
                fill="none"
                stroke="currentColor"
                stroke-width="1.8"
                stroke-linecap="round"
                stroke-linejoin="round">
                <path d="M10 17l5-5-5-5"/>
                <path d="M15 12H3"/>
                <path d="M15 3h5a1 1 0 0 1 1 1v16a1 1 0 0 1-1 1h-5"/>
            </svg>`,

        arrow:`
            <svg viewBox="0 0 24 24"
                fill="none"
                stroke="currentColor"
                stroke-width="1.8"
                stroke-linecap="round">
                <path d="m9 18 6-6-6-6"/>
            </svg>`,

        clock:`
            <svg width="21" height="21"
                viewBox="0 0 24 24"
                fill="none"
                stroke="currentColor"
                stroke-width="1.7"
                stroke-linecap="round">
                <circle cx="12" cy="12" r="9"/>
                <path d="M12 7v5l3 2"/>
            </svg>`,

        history:`
            <svg width="21" height="21"
                viewBox="0 0 24 24"
                fill="none"
                stroke="currentColor"
                stroke-width="1.7"
                stroke-linecap="round"
                stroke-linejoin="round">
                <path d="M3 12a9 9 0 1 1 3 6.7"/>
                <path d="M3 4v8h8"/>
                <path d="M12 7v5l3 2"/>
            </svg>`

    };


    function make(tag,cls,text){

        const el=document.createElement(tag);

        if(cls)el.className=cls;

        if(text!==undefined)el.textContent=text;

        return el;

    }


    function findSidebar(){

        return document.querySelector(
            ".sidebar, aside, #sidebar"
        );

    }


    function readAccount(){

        const name=document.querySelector(
            "#accountName, #adminName, #headerName, "+
            ".topbar-user strong, .account-name"
        );

        const role=document.querySelector(
            "#accountRole, #adminRole, "+
            ".account-role"
        );

        if(!name || !role)return null;

        const roleText=role.textContent.trim()
            .replace(/^SuperAdmin$/i,"Super Admin")
            .replace(/^ReadOnly$/i,"Read Only");

        return {

            name:name.textContent.trim(),

            role:roleText

        };

    }


    // =====================================
    // SIDEBAR PROFILE IDENTITY
    // =====================================

    function updateSidebar(){

        const sidebar=findSidebar();

        if(!sidebar)return;

        const items=Array.from(

            sidebar.querySelectorAll(
                "a,button"
            )

        );

        const profile=items.find(el=>

            el.classList.contains(
                "ux-sidebar-profile"
            ) ||

            el.textContent.trim()==="My Profile" ||

            el.getAttribute("href")==="/admin/profile"

        );

        const logout=items.find(el=>

            el.classList.contains(
                "ux-sidebar-logout"
            ) ||

            /^log\s*out$/i.test(
                el.textContent.trim()
            ) ||

            el.getAttribute("href")==="/admin/logout"

        );

        if(logout){

            logout.classList.add(
                "ux-sidebar-logout"
            );

        }

        const account=readAccount();

        if(!profile || !account)return;

        profile.classList.add(
            "ux-sidebar-profile"
        );

        profile.setAttribute(
            "aria-label","My Profile"
        );

        profile.title="My Profile";

        if(!profile.querySelector(
            ".ux-sidebar-identity"
        )){

            const avatar=make(
                "span","ux-sidebar-avatar"
            );

            const identity=make(
                "span","ux-sidebar-identity"
            );

            identity.append(

                make("span","ux-sidebar-name"),

                make("span","ux-sidebar-role")

            );

            const arrow=make(
                "span","ux-sidebar-arrow"
            );

            arrow.innerHTML=icons.arrow;

            profile.replaceChildren(
                avatar,identity,arrow
            );

        }

        const name=profile.querySelector(
            ".ux-sidebar-name"
        );

        const role=profile.querySelector(
            ".ux-sidebar-role"
        );

        const avatar=profile.querySelector(
            ".ux-sidebar-avatar"
        );

        const initial=account.name
            .trim().charAt(0).toUpperCase();

        if(name.textContent!==account.name){

            name.textContent=account.name;

        }

        if(role.textContent!==account.role){

            role.textContent=account.role;

        }

        if(avatar.textContent!==initial){

            avatar.textContent=initial;

        }

    }


    // =====================================
    // LOGOUT CONFIRMATION
    // =====================================

    let approvedLogout=null;

    function confirmLogout(target){

        if(document.querySelector(
            ".ux-logout-dialog"
        ))return;

        const dialog=make(
            "dialog","ux-logout-dialog"
        );

        dialog.setAttribute(
            "aria-labelledby","uxLogoutTitle"
        );

        const symbol=make(
            "div","ux-logout-symbol"
        );

        symbol.innerHTML=icons.logout;

        const title=make(
            "h2","","Log out?"
        );

        title.id="uxLogoutTitle";

        const description=make(

            "p","",

            "Are you sure you want to log out of UniXStudy? "+
            "You will need to sign in again to access the administrator portal."

        );

        const actions=make(
            "div","ux-logout-actions"
        );

        const cancel=make(
            "button","ux-logout-cancel","Cancel"
        );

        const confirm=make(
            "button","ux-logout-confirm","Log Out"
        );

        cancel.type="button";
        confirm.type="button";

        function close(){

            dialog.close();
            dialog.remove();

        }

        cancel.onclick=close;

        confirm.onclick=()=>{

            confirm.disabled=true;

            close();

            // Continue through the original logout handler.
            // Do not replace the server-side logout logic.

            approvedLogout=target;

            target.click();

            approvedLogout=null;

        };

        dialog.addEventListener(
            "cancel",event=>{

                event.preventDefault();

                close();

            }
        );

        actions.append(
            cancel,confirm
        );

        dialog.append(
            symbol,title,description,actions
        );

        document.body.append(dialog);

        dialog.showModal();

        cancel.focus();

    }


    document.addEventListener(

        "click",

        event=>{

            const target=event.target.closest(
                "a,button"
            );

            if(!target)return;

            if(target===approvedLogout)return;

            const sidebar=findSidebar();

            if(!sidebar ||
               !sidebar.contains(target))return;

            const logout=

                target.classList.contains(
                    "ux-sidebar-logout"
                ) ||

                target.getAttribute("href")
                    ==="/admin/logout" ||

                /^log\s*out$/i.test(
                    target.textContent.trim()
                );

            if(!logout)return;

            event.preventDefault();

            event.stopImmediatePropagation();

            confirmLogout(target);

        },

        true

    );


    // =====================================
    // PASSWORD EYE ICONS
    // =====================================

    function updatePasswordIcons(){

        document.querySelectorAll(
            "button"
        ).forEach(button=>{

            const text=button.textContent.trim();

            if(!/^(Show|Hide)$/i.test(text) &&
               !button.classList.contains(
                   "ux-password-eye"
               ))return;

            let wrapper=button.parentElement;

            let input=null;

            for(let depth=0;
                wrapper && depth<3;
                depth++){

                input=wrapper.querySelector(

                    'input[type="password"],'+
                    'input[autocomplete="current-password"],'+
                    'input[autocomplete="new-password"],'+
                    'input[id*="password" i],'+
                    'input[name*="password" i]'

                );

                if(input)break;

                wrapper=wrapper.parentElement;

            }

            if(!input)return;

            
            // PASSWORD_INSIDE_FIELD_V2

            let field=input.closest(
                ".ux-password-field"
            );

            if(!field){

                field=document.createElement("div");

                field.className="ux-password-field";

                input.before(field);

                field.append(input,button);

            }else if(button.parentElement!==field){

                field.append(button);

            }

            button.type="button";

            const visible=input.type==="text";

            button.classList.add(
                "ux-password-eye"
            );

            button.dataset.visible=String(visible);

            const label=visible

                ?"Hide password"

                :"Show password";

            button.title=label;

            button.setAttribute(
                "aria-label",label
            );

            button.setAttribute(
                "aria-pressed",String(visible)
            );

            // Existing Show/Hide handler remains unchanged.
            // Only its visual representation is replaced.

        });

    }


    // =====================================
    // MY PROFILE LAYOUT
    // =====================================

    function findCard(heading){

        return heading.closest(

            ".panel, .card, .profile-card, "+
            ".profile-panel, .profile-section, "+
            "section"

        );

    }


    function updateProfile(){

        if(!location.pathname
            .replace(/\/$/,"")
            .endsWith("/profile"))return;

        const main=document.querySelector(

            "#view, #pageContent, main"

        ) || document.body;

        const headings=Array.from(

            main.querySelectorAll(
                "h1,h2,h3,h4"
            )

        );

        headings.forEach(heading=>{

            const text=heading.textContent.trim();

            if(text==="My Profile"){

                if(heading.parentElement &&
                   !heading.closest("header")){

                    heading.parentElement.classList.add(
                        "ux-profile-heading"
                    );

                }

            }

            if(

                text==="Personal Information" ||

                text==="Security" ||

                text==="Account Security" ||

                text==="Last Login Information" ||

                text==="Login Activity"

            ){

                const card=findCard(heading);

                if(card){

                    card.classList.add(
                        "ux-profile-section"
                    );

                }

            }

            if(text==="Security"){

                heading.textContent=
                    "Account Security";

            }

        });


        // Change label only, not database fields.

        main.querySelectorAll(
            "label,span,p,div"
        ).forEach(el=>{

            

            if(el.textContent.trim()==="Member Since" && !el.querySelector("input,button,select")){

                el.textContent="Admin Since";

            }

        });


        // Centre existing profile header.

        const avatar=main.querySelector(
            ".profile-avatar"
        );

        if(avatar && avatar.parentElement){

            avatar.parentElement.classList.add(
                "ux-profile-hero"
            );

        }

        main.querySelectorAll(

            ".profile-header, "+
            ".profile-hero, "+
            ".profile-summary"

        ).forEach(el=>{

            el.classList.add(
                "ux-profile-hero"
            );

        });

    }


    // =====================================
    // LAST LOGIN INFORMATION
    // =====================================

    function updateLoginActivity(){

        const card=document.querySelector(
            "#adminLastLogin"
        );

        if(!card)return;

        card.classList.add(
            "ux-profile-section"
        );

        if(card.dataset.uxRefined==="true")return;

        const values=Array.from(
            card.querySelectorAll("p")
        );

        if(values.length<2)return;

        const current=values[0].textContent.trim();

        const previous=values[1].textContent.trim();

        const title=make(
            "h3","","Login Activity"
        );

        function row(label,value,isCurrent){

            const item=make(
                "div","ux-login-activity-row"
            );

            const icon=make(

                "span",

                "ux-activity-icon"+
                (isCurrent?" current":"")

            );

            icon.innerHTML=isCurrent

                ?icons.clock

                :icons.history;

            const content=make(
                "div","ux-activity-content"
            );

            content.append(

                make(
                    "span",
                    "ux-activity-label",
                    label
                ),

                make(
                    "span",
                    "ux-activity-date",
                    value
                )

            );

            item.append(
                icon,content
            );

            if(isCurrent){

                item.append(

                    make(
                        "span",
                        "ux-activity-status",
                        "Current session"
                    )

                );

            }

            return item;

        }

        card.dataset.uxRefined="true";

        card.replaceChildren(

            title,

            row(
                "Current Login",
                current,
                true
            ),

            row(
                "Previous Login",
                previous,
                false
            )

        );

    }


    // =====================================
    // AJAX COMPATIBILITY
    // =====================================

    let queued=false;

    function refreshDesign(){

        queued=false;

        updateSidebar();

        updateProfile();

        updatePasswordIcons();

        updateLoginActivity();

    }

    function schedule(){

        if(queued)return;

        queued=true;

        requestAnimationFrame(
            refreshDesign
        );

    }

    function start(){

        refreshDesign();

        const observer=new MutationObserver(
            schedule
        );

        observer.observe(document.body,{

            childList:true,

            subtree:true,

            characterData:true,

            attributes:true,

            attributeFilter:["type"]

        });

        window.addEventListener(
            "popstate",schedule
        );

        document.addEventListener(
            "click",schedule
        );

        console.log(
            "[UniXStudy] Profile refinement loaded"
        );

    }

    if(document.readyState==="loading"){

        document.addEventListener(
            "DOMContentLoaded",start,
            {once:true}
        );

    }else{

        start();

    }

})();



/* UX_PROFILE_UNIFIED_START */

(()=>{

    "use strict";

    function isProfile(){

        return location.pathname
            .replace(/\/$/, "")
            .endsWith("/profile");

    }

    function findCard(title){

        const heading = Array.from(
            document.querySelectorAll("h1,h2,h3,h4")
        ).find(el=>

            el.textContent.trim() === title &&

            !el.closest(
                "header, .topbar, aside, .sidebar"
            )

        );

        if(!heading)return null;

        return heading.closest(

            ".ux-profile-section, "+
            ".profile-card, "+
            ".profile-panel, "+
            ".panel, .card, section"

        );

    }

    function commonParent(elements){

        let parent = elements[0].parentElement;

        while(parent){

            if(elements.every(
                el=>parent.contains(el)
            ))return parent;

            parent=parent.parentElement;

        }

        return null;

    }

    function unifyProfile(){

        const active = isProfile();

        document.body.classList.toggle(
            "ux-profile-unified-page",
            active
        );

        if(!active)return;

        const personal = findCard(
            "Personal Information"
        );

        const security = findCard(
            "Account Security"
        ) || findCard("Security");

        const activity = document.getElementById(
            "adminLastLogin"
        ) || findCard("Login Activity");

        const cards = Array.from(
            new Set(
                [personal,security,activity].filter(Boolean)
            )
        );

        if(cards.length < 2)return;

        const host = commonParent(cards);

        if(!host || host===document.body)return;

        if(host.querySelector("aside,.sidebar"))return;

        host.classList.add(
            "ux-profile-unified-host"
        );

        cards.forEach(card=>{

            card.classList.add(
                "ux-profile-unified-card"
            );

            // Remove different width restrictions
            // between the cards and their common parent.

            let parent=card.parentElement;

            while(parent && parent!==host){

                parent.classList.add(
                    "ux-profile-unified-wrapper"
                );

                parent=parent.parentElement;

            }

        });

        const title = Array.from(
            host.querySelectorAll("h1,h2,h3")
        ).find(el=>

            el.textContent.trim()==="My Profile" &&

            !el.closest("header,.topbar")

        );

        if(title && title.parentElement){

            title.parentElement.classList.add(
                "ux-profile-unified-heading"
            );

        }

        // Keep the existing profile identity
        // while matching the other portal pages.

        if(personal){

            const hero=personal.querySelector(
                ".ux-profile-hero, "+
                ".profile-header, "+
                ".profile-summary, "+
                ".profile-hero"
            );

            if(hero){

                hero.classList.add(
                    "ux-profile-horizontal-hero"
                );

            }

        }

        if(security){

            installPasswordValidation(security);

        }

    }


    // ======================================
    // CUSTOM PASSWORD VALIDATION
    // ======================================

    function installPasswordValidation(card){

        const inputs = Array.from(
            card.querySelectorAll(
                ".ux-password-field > input"
            )
        );

        if(inputs.length!==3)return;

        const form=inputs[0].closest("form");

        if(!form)return;

        if(!inputs.every(
            input=>form.contains(input)
        ))return;

        if(form.dataset.uxValidation==="true")return;

        form.dataset.uxValidation="true";

        form.noValidate=true;

        const labels=[
            "Current password",
            "New password",
            "Confirm new password"
        ];

        function setError(input,message){

            const field=input.closest(
                ".ux-password-field"
            );

            if(!field)return;

            let error=field.nextElementSibling;

            if(
                !error ||
                !error.classList.contains(
                    "ux-profile-field-error"
                )
            ){

                error=document.createElement("div");

                error.className=
                    "ux-profile-field-error";

                error.id=
                    "ux-profile-error-" +
                    inputs.indexOf(input);

                error.setAttribute(
                    "aria-live","polite"
                );

                field.after(error);

                input.setAttribute(
                    "aria-describedby",error.id
                );

            }

            error.textContent=message;

            error.hidden=!message;

            input.classList.toggle(
                "ux-profile-invalid",
                Boolean(message)
            );

            input.setAttribute(
                "aria-invalid",
                String(Boolean(message))
            );

        }

        function validate(index){

            const input=inputs[index];

            const value=input.value;

            let error="";

            if(!value){

                error=labels[index]+
                    " is required.";

            }else if(
                index===1 &&
                value.length<12
            ){

                error=
                    "Use at least 12 characters.";

            }else if(
                index===1 &&
                value===inputs[0].value
            ){

                error=
                    "Choose a different password.";

            }else if(
                index===2 &&
                value!==inputs[1].value
            ){

                error="Passwords do not match.";

            }

            setError(input,error);

            return !error;

        }

        inputs.forEach((input,index)=>{

            input.addEventListener(
                "blur",
                ()=>validate(index)
            );

            input.addEventListener(
                "input",
                ()=>{

                    if(input.classList.contains(
                        "ux-profile-invalid"
                    )){

                        validate(index);

                    }

                    if(
                        index===1 &&
                        inputs[2].value
                    ){

                        validate(2);

                    }

                }
            );

        });

        form.addEventListener(

            "submit",

            event=>{

                const results=inputs.map(
                    (_,index)=>validate(index)
                );

                const firstInvalid=
                    results.indexOf(false);

                if(firstInvalid!==-1){

                    event.preventDefault();

                    event.stopImmediatePropagation();

                    inputs[firstInvalid].focus();

                }

                // Valid submissions continue through
                // the original password change handler.

            },

            true

        );

    }


    // ======================================
    // SUPPORT EXISTING AJAX NAVIGATION
    // ======================================

    let pending=false;

    function schedule(){

        if(pending)return;

        pending=true;

        requestAnimationFrame(()=>{

            pending=false;

            unifyProfile();

        });

    }

    function start(){

        unifyProfile();

        new MutationObserver(schedule).observe(

            document.body,

            {
                childList:true,
                subtree:true
            }

        );

        window.addEventListener(
            "popstate",schedule
        );

        document.addEventListener(
            "click",schedule
        );

        console.log(
            "[PROFILE] Unified layout loaded"
        );

    }

    if(document.readyState==="loading"){

        document.addEventListener(
            "DOMContentLoaded",
            start,
            {once:true}
        );

    }else{

        start();

    }

})();

/* UX_PROFILE_UNIFIED_END */

