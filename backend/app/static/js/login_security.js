
document.addEventListener("DOMContentLoaded",()=>{

    const form=document.querySelector("form");

    if(!form)return;

    const email=form.querySelector(
        'input[type="email"], input[name="email"], #email'
    );

    const password=form.querySelector(
        'input[type="password"], #password'
    );

    const submit=form.querySelector(
        'button[type="submit"], .submit'
    );

    if(!email || !password || !submit)return;

    form.noValidate=true;

    email.autocomplete="username";
    password.autocomplete="current-password";

    const icons={

        email:'<svg viewBox="0 0 24 24"><rect x="3" y="5" width="18" height="14" rx="3"/><path d="m3 7 9 6 9-6"/></svg>',

        lock:'<svg viewBox="0 0 24 24"><rect x="5" y="10" width="14" height="11" rx="2"/><path d="M8 10V7a4 4 0 0 1 8 0v3"/></svg>',

        eye:'<svg viewBox="0 0 24 24"><path d="M2 12s4-7 10-7 10 7 10 7-4 7-10 7-10-7-10-7Z"/><circle cx="12" cy="12" r="3"/></svg>',

        hidden:'<svg viewBox="0 0 24 24"><path d="m3 3 18 18M10 5a11 11 0 0 1 2 0c6 0 10 7 10 7a17 17 0 0 1-3 4M6 6a17 17 0 0 0-4 6s4 7 10 7a10 10 0 0 0 4-1"/></svg>',

        success:'<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="10"/><path d="m7 12 3 3 7-7"/></svg>',

        error:'<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="10"/><path d="M12 7v6M12 16v1"/></svg>',

        close:'<svg viewBox="0 0 24 24"><path d="m6 6 12 12M18 6 6 18"/></svg>'

    };

    function E(tag,cls,text){

        const node=document.createElement(tag);

        if(cls)node.className=cls;

        if(text!==undefined)node.textContent=text;

        return node;

    }

    function makeField(input,key){

        const existing=input.closest(
            ".password-input-wrapper"
        );

        const wrapper=E("div","secure-login-field");

        if(existing){

            existing.before(wrapper);
            wrapper.append(input);
            existing.remove();

        }else{

            input.before(wrapper);
            wrapper.append(input);

        }

        const icon=E("span","login-field-icon");

        icon.innerHTML=icons[key];

        wrapper.append(icon);

        const error=E("div","login-inline-error");

        error.id="login-validation-"+key;
        error.hidden=true;

        error.setAttribute("aria-live","polite");

        wrapper.after(error);

        input.setAttribute("aria-describedby",error.id);

        return {input,wrapper,error};

    }

    const ef=makeField(email,"email");
    const pf=makeField(password,"lock");

    form.querySelectorAll(".toggle-password")
        .forEach(node=>node.remove());

    function attachEye(input,wrapper){

        const eye=E("button","secure-password-eye");

        eye.type="button";

        function update(){

            const visible=input.type==="text";

            eye.innerHTML=visible
                ?icons.hidden
                :icons.eye;

            eye.title=visible
                ?"Hide password"
                :"Show password";

            eye.setAttribute("aria-label",eye.title);

            eye.setAttribute(
                "aria-pressed",String(visible)
            );

        }

        eye.onclick=()=>{

            input.type=input.type==="password"
                ?"text":"password";

            update();

        };

        wrapper.append(eye);

        input.classList.add("has-eye");

        update();

    }

    attachEye(password,pf.wrapper);


    // FLUTTER EMAIL VALIDATION

    function validateEmail(value){

        const e=value.trim();

        if(!e)
            return "Email address is required.";

        if(/\s/.test(e))
            return "Remove spaces from email address.";

        const parts=e.split("@");

        if(parts.length===1)
            return "Missing '@' symbol.";

        if(parts.length>2)
            return "Use only one '@' symbol.";

        if(!parts[0])
            return "Enter a username before '@'.";

        const domain=parts[1];

        if(!domain)
            return "Enter a domain after '@'.";

        if(domain.startsWith("."))
            return "Enter a domain name before the dot.";

        if(!domain.includes("."))
            return "Add a domain extension (e.g. .com).";

        if(domain.endsWith("."))
            return "Enter an extension after '.'.";

        const pattern=/^[A-Za-z0-9.!#$%&'*+/=?^_\x60\x7B\x7C\x7D~-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$/;

        if(!pattern.test(e))
            return "Check your email address format.";

        if(e.length>254)
            return "Email address is too long.";

        return "";

    }

    function fieldError(field,message){

        field.error.textContent=message;
        field.error.hidden=!message;

        field.wrapper.classList.toggle(
            "invalid",Boolean(message)
        );

        field.input.setAttribute(
            "aria-invalid",String(Boolean(message))
        );

        return !message;

    }

    email.addEventListener("blur",()=>{

        fieldError(ef,validateEmail(email.value));

    });

    email.addEventListener("input",()=>{

        if(!ef.error.hidden)
            fieldError(ef,validateEmail(email.value));

    });

    password.addEventListener("input",()=>{

        if(password.value)
            fieldError(pf,"");

    });

    password.addEventListener("blur",()=>{

        fieldError(
            pf,password.value?"":"Password is required."
        );

    });


    // CAPS LOCK WARNING

    const caps=E(
        "div","login-caps-warning","Caps Lock is on."
    );

    caps.hidden=true;

    pf.error.after(caps);

    function checkCaps(event){

        caps.hidden=!event.getModifierState("CapsLock");

    }

    password.addEventListener("keydown",checkCaps);
    password.addEventListener("keyup",checkCaps);

    password.addEventListener("blur",()=>{

        caps.hidden=true;

    });


    // REMEMBER EMAIL ONLY

    const rememberLabel=E("label","login-remember");
    const remember=E("input");

    remember.type="checkbox";

    rememberLabel.append(
        remember,
        document.createTextNode("Remember me")
    );

    submit.before(rememberLabel);

    const rememberKey="unixstudy_admin_remembered_email";

    try{

        const saved=localStorage.getItem(rememberKey);

        if(saved){

            email.value=saved;
            remember.checked=true;

        }

    }catch(error){}

    remember.onchange=()=>{

        if(!remember.checked){

            try{

                localStorage.removeItem(rememberKey);

            }catch(error){}

        }

    };


    // SUCCESS AND ERROR TOASTS

    function toast(message,error=false){

        document.querySelectorAll(".secure-login-toast")
            .forEach(node=>node.remove());

        const box=E(
            "div",
            "secure-login-toast"+(error?" error":"")
        );

        box.setAttribute(
            "role",error?"alert":"status"
        );

        const icon=E("span","login-toast-icon");

        icon.innerHTML=error
            ?icons.error:icons.success;

        const body=E("div");

        body.append(
            E("strong","",error?"Sign in failed":"Success"),
            E("p","",message)
        );

        const close=E("button","login-toast-close");

        close.type="button";
        close.innerHTML=icons.close;
        close.setAttribute("aria-label","Dismiss");

        close.onclick=()=>box.remove();

        box.append(icon,body,close);

        document.body.append(box);

        setTimeout(()=>box.remove(),5000);

    }


    async function request(path,payload){

        const response=await fetch(path,{

            method:"POST",
            credentials:"same-origin",

            headers:{
                "Content-Type":"application/json"
            },

            body:JSON.stringify(payload)

        });

        let result;

        try{

            result=await response.json();

        }catch(error){

            throw Error(
                "Server unavailable. Please try again."
            );

        }

        
        // LOGIN_HTTP_429_V1

        if(
            response.status === 429 &&
            path === "/admin/web-login"
        ){

            await checkAccountLock();

        }

        if(!response.ok){

            throw Error(
                typeof result.detail==="string"
                    ?result.detail
                    :"Unable to complete the request."
            );

        }

        return result;

    }


    // INITIAL PASSWORD CHANGE DIALOG

    function initialPasswordDialog(initialPassword=""){

        if(document.querySelector(
            ".initial-password-dialog"
        ))return;

        const dialog=E(
            "dialog","initial-password-dialog"
        );

        const changeForm=E("form");

        changeForm.noValidate=true;

        changeForm.append(

            E("h2","","Set your password"),

            E(
                "p","",
                "You can set a personal password now or continue using your initial password."
            )

        );

        const fields={};

        [
            ["current","Current Password"],
            ["new","New Password"],
            ["confirm","Confirm New Password"]

        ].forEach(([key,label])=>{

            const group=E("label","initial-password-group");

            group.append(E("span","",label));

            const input=E("input");

            input.type="password";

            input.autocomplete=key==="current"
                ?"current-password"
                :"new-password";

            const wrapper=E(
                "div","secure-login-field initial-field"
            );

            wrapper.append(input);

            attachEye(input,wrapper);

            group.append(wrapper);

            fields[key]=input;

            // INITIAL_CURRENT_PASSWORD_V1

            if(key==="current" && initialPassword){

                input.value=initialPassword;

                group.style.display="none";

            }


            changeForm.append(group);

        });

        const error=E("div","initial-password-error");

        const save=E(
            "button","initial-save","Save Password"
        );

        save.type="submit";

        const cancel=E(
            "button","initial-cancel","Skip for Now"
        );

        cancel.type="button";

        async function skipPassword(){

            cancel.disabled=true;
            save.disabled=true;

            try{

                await request(
                    "/admin/security/skip-initial-password",
                    {}
                );

                dialog.close();
                dialog.remove();

                toast("Signed in successfully.");

                setTimeout(()=>{

                    location.assign(
                        "/admin/dashboard"
                    );

                },800);

            }catch(err){

                error.textContent=err.message;

                cancel.disabled=false;
                save.disabled=false;

            }

        }

        cancel.onclick=skipPassword;

        const closeButton=E(
            "button","initial-dialog-close"
        );

        closeButton.type="button";

        closeButton.innerHTML=icons.close;

        closeButton.setAttribute(
            "aria-label","Skip password setup"
        );

        closeButton.onclick=skipPassword;

        dialog.prepend(closeButton);

        changeForm.append(

            E("small","","Use at least 12 characters."),

            error,save,cancel

        );

        changeForm.onsubmit=async event=>{

            event.preventDefault();

            error.textContent="";

            if(!fields.current.value){

                error.textContent=
                    "Current password is required.";

                return;

            }

            if(fields.new.value.length<12){

                error.textContent=
                    "Use at least 12 characters.";

                return;

            }

            if(fields.new.value!==fields.confirm.value){

                error.textContent=
                    "Passwords do not match.";

                return;

            }

            save.disabled=true;
            save.textContent="Saving...";

            try{

                await request(
                    "/admin/security/change-initial-password",
                    {
                        current_password:fields.current.value,
                        new_password:fields.new.value
                    }
                );

                dialog.close();
                dialog.remove();

                password.value="";

                toast(
                    "Password changed. Please sign in again."
                );

                password.focus();

            }catch(err){

                error.textContent=err.message;

            }finally{

                save.disabled=false;
                save.textContent="Save Password";

            }

        };

        dialog.addEventListener(
            "cancel",event=>{event.preventDefault();skipPassword();}
        );

        dialog.append(changeForm);

        document.body.append(dialog);

        dialog.showModal();

    }


    // LOGIN SUBMIT

    let busy=false;


    // ACCOUNT_LOCK_UI_V1

    let lockedUntil = 0;
    let lockedEmail = "";
    let lockCheckVersion = 0;
    let lockChecking = false;

    const lockNotice = E(
        "div","login-lock-notice"
    );

    lockNotice.hidden = true;

    submit.after(lockNotice);

    function normalEmail(){

        return email.value.trim().toLowerCase();

    }

    function updateLockButton(){

        const remaining = lockedEmail === normalEmail()

            ? Math.max(
                0,
                Math.ceil(
                    (lockedUntil-Date.now())/1000
                )
            )

            : 0;

        lockNotice.hidden = remaining === 0;

        if(remaining > 0){

            const time =
                String(Math.floor(remaining/60)).padStart(2,"0") + ":" + String(remaining%60).padStart(2,"0");

            lockNotice.textContent = "This account is temporarily locked.";

            submit.disabled = true;

            submit.innerHTML =
                icons.lock +
                '<span>Try again in ' + time + '</span>';

            submit.classList.add(
                "login-locked"
            );

            return;

        }

        submit.classList.remove(
            "login-locked"
        );

        if(!busy){

            submit.disabled = lockChecking;

            submit.textContent = "Sign In";

        }

    }


    async function checkAccountLock(){

        const account = normalEmail();

        const version = ++lockCheckVersion;

        if(validateEmail(account)){

            lockChecking = false;

            lockedEmail = "";
            lockedUntil = 0;

            updateLockButton();

            return;

        }

        lockChecking = true;

        updateLockButton();

        try{

            const result = await request(

                "/admin/security/login-lock",

                {email:account}

            );

            if(
                version !== lockCheckVersion ||
                account !== normalEmail()
            )return;

            lockedEmail = account;

            lockedUntil = Date.now() +

                Math.max(
                    0,
                    Number(result.remaining_seconds)||0
                )*1000;

        }catch(error){

            // Login endpoint still enforces the lock.

        }finally{

            if(version === lockCheckVersion){

                lockChecking = false;

                updateLockButton();

            }

        }

    }

    email.addEventListener(
        "input",
        checkAccountLock
    );

    email.addEventListener(
        "change",
        checkAccountLock
    );

    setInterval(
        updateLockButton,
        1000
    );

    checkAccountLock();

    

    form.addEventListener(
        "submit",
        async event=>{

            event.preventDefault();
            event.stopImmediatePropagation();

            if(busy || lockChecking || (lockedEmail===normalEmail() && lockedUntil>Date.now()))return;

            const validEmail=fieldError(
                ef,validateEmail(email.value)
            );

            const validPassword=fieldError(
                pf,password.value
                    ?""
                    :"Password is required."
            );

            if(!validEmail || !validPassword){

                if(!validEmail)email.focus();
                else password.focus();

                return;

            }

            busy=true;
            submit.disabled=true;

            submit.replaceChildren(

                E("span","login-spinner"),

                document.createTextNode("Signing in...")

            );

            let redirecting=false;

            try{

                const result=await request(
                    "/admin/web-login",
                    {
                        email:email.value.trim(),
                        password:password.value
                    }
                );

                try{

                    if(remember.checked){

                        localStorage.setItem(
                            rememberKey,email.value.trim()
                        );

                    }else{

                        localStorage.removeItem(rememberKey);

                    }

                }catch(error){}

                
                if(result.must_change_password){

                    const initial=password.value;

                    password.value="";

                    initialPasswordDialog(initial);


                    return;

                }

                redirecting=true;

                toast("Signed in successfully.");

                setTimeout(()=>{

                    location.assign("/admin/dashboard");

                },800);

            }catch(error){

                toast(error.message,true);

            }finally{

                if(!redirecting){

                    busy=false;
                    updateLockButton();

                }

            }

        },
        true
    );

    // Restore unfinished initial password change.

    fetch(
        "/admin/security/session",
        {
            credentials:"same-origin",
            cache:"no-store"
        }
    ).then(async response=>{

        if(!response.ok)return;

        const result=await response.json();

        if(result.must_change_password){

            initialPasswordDialog();

        }

    }).catch(()=>{});

    if(new URLSearchParams(location.search)
        .get("reason")==="session-expired"){

        toast(
            "Your session has expired. Please sign in again.",
            true
        );

    }

});
