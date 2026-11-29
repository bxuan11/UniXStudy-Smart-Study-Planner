
const PAGE = document.body.dataset.adminPage || "";

const COLORS = {
    Low: "#22c55e",
    Medium: "#f59e0b",
    High: "#ef4444",
    Pending: "#f59e0b",
    Sent: "#6366f1",
    Delivered: "#22c55e",
    Failed: "#ef4444",
    Read: "#14b8a6",
    Other: "#94a3b8"
};

function showMessage(message) {
    const box = document.getElementById("message");
    if (box) box.textContent = message || "";
}

async function api(url, options = {}) {
    const response = await fetch(url, {
        credentials: "same-origin",
        ...options
    });

    if (response.status === 401) {
        window.location.href = "/admin/login";
        return null;
    }

    const contentType =
        response.headers.get("content-type") || "";

    const data = contentType.includes("application/json")
        ? await response.json()
        : await response.text();

    if (!response.ok) {
        throw new Error(
            typeof data === "object"
                ? data.detail || "Unable to load data"
                : `Request failed (${response.status})`
        );
    }

    return data;
}

function getRecords(data) {
    if (Array.isArray(data)) return data;
    if (data && Array.isArray(data.records)) {
        return data.records;
    }
    if (data && Array.isArray(data.data)) {
        return data.data;
    }
    return [];
}

function displayValue(value) {
    if (value === null || value === undefined) return "—";
    if (typeof value === "object") return JSON.stringify(value);
    return String(value);
}

function renderTable(records) {
    const head = document.getElementById("tableHead");
    const body = document.getElementById("tableBody");

    if (!head || !body) return;

    head.replaceChildren();
    body.replaceChildren();

    if (!records.length) {
        const row = document.createElement("tr");
        const cell = document.createElement("td");
        cell.textContent = "No records available.";
        row.appendChild(cell);
        body.appendChild(row);
        return;
    }

    const fields = [...new Set(
        records.flatMap(record => Object.keys(record))
    )];

    const header = document.createElement("tr");

    fields.forEach(field => {
        const th = document.createElement("th");
        th.textContent = field;
        header.appendChild(th);
    });

    head.appendChild(header);

    records.forEach(record => {
        const row = document.createElement("tr");

        fields.forEach(field => {
            const cell = document.createElement("td");
            cell.textContent = displayValue(record[field]);
            row.appendChild(cell);
        });

        body.appendChild(row);
    });
}

function emptyChart(target, message) {
    if (!target) return;

    target.replaceChildren();

    const paragraph = document.createElement("p");
    paragraph.className = "empty-state";
    paragraph.textContent = message;

    target.appendChild(paragraph);
}

function makeSVG(tag, attributes = {}) {
    const element = document.createElementNS(
        "http://www.w3.org/2000/svg",
        tag
    );

    Object.entries(attributes).forEach(([key, value]) => {
        element.setAttribute(key, String(value));
    });

    return element;
}

function renderDonut(target, entries, centerLabel = "Total") {
    if (!target) return;

    const values = entries.map(item => ({
        label: String(item.label),
        value: Math.max(0, Number(item.value) || 0),
        color: item.color || COLORS.Other
    }));

    const total = values.reduce(
        (sum, item) => sum + item.value,
        0
    );

    if (total <= 0) {
        emptyChart(target, "No report data available.");
        return;
    }

    target.replaceChildren();

    const wrapper = document.createElement("div");
    wrapper.className = "donut-layout";

    const svg = makeSVG("svg", {
        viewBox: "0 0 240 240",
        class: "donut-svg",
        role: "img",
        "aria-label": values
            .map(item => `${item.label}: ${item.value}`)
            .join(", ")
    });

    const radius = 78;
    const circumference = 2 * Math.PI * radius;

    svg.appendChild(makeSVG("circle", {
        cx: 120,
        cy: 120,
        r: radius,
        fill: "none",
        stroke: "#e9eaf2",
        "stroke-width": 25
    }));

    let offset = 0;

    values.forEach(item => {
        if (item.value <= 0) return;

        const length = item.value / total * circumference;

        svg.appendChild(makeSVG("circle", {
            cx: 120,
            cy: 120,
            r: radius,
            fill: "none",
            stroke: item.color,
            "stroke-width": 25,
            "stroke-dasharray": `${length} ${circumference}`,
            "stroke-dashoffset": -offset,
            transform: "rotate(-90 120 120)"
        }));

        offset += length;
    });

    const centerNumber = makeSVG("text", {
        x: 120,
        y: 116,
        "text-anchor": "middle",
        "font-size": 32,
        "font-weight": 700,
        fill: "#24243c"
    });
    centerNumber.textContent = total;

    const centerText = makeSVG("text", {
        x: 120,
        y: 140,
        "text-anchor": "middle",
        "font-size": 12,
        fill: "#777b91"
    });
    centerText.textContent = centerLabel;

    svg.append(centerNumber, centerText);

    const legend = document.createElement("div");
    legend.className = "chart-legend";

    values.forEach(item => {
        const row = document.createElement("div");
        row.className = "legend-row";

        const label = document.createElement("span");
        label.className = "legend-label";

        const dot = document.createElement("i");
        dot.className = "legend-dot";
        dot.style.backgroundColor = item.color;

        label.append(dot, document.createTextNode(item.label));

        const number = document.createElement("strong");
        number.textContent = item.value;

        row.append(label, number);
        legend.appendChild(row);
    });

    wrapper.append(svg, legend);
    target.appendChild(wrapper);
}

function renderBars(target, entries) {
    if (!target) return;

    const values = entries.map(item => ({
        label: String(item.label),
        value: Math.max(0, Number(item.value) || 0),
        color: item.color || "#7265e8"
    }));

    if (!values.length) {
        emptyChart(target, "No report data available.");
        return;
    }

    target.replaceChildren();

    const max = Math.max(1, ...values.map(item => item.value));

    const wrapper = document.createElement("div");
    wrapper.className = "bar-chart";

    values.forEach(item => {
        const row = document.createElement("div");
        row.className = "bar-row";

        const label = document.createElement("span");
        label.className = "bar-label";
        label.textContent = item.label;

        const track = document.createElement("div");
        track.className = "bar-track";

        const fill = document.createElement("div");
        fill.className = "bar-fill";
        fill.style.width = `${item.value / max * 100}%`;
        fill.style.backgroundColor = item.color;

        const number = document.createElement("strong");
        number.className = "bar-number";
        number.textContent = item.value;

        track.appendChild(fill);
        row.append(label, track, number);
        wrapper.appendChild(row);
    });

    target.appendChild(wrapper);
}

function normalizeRisk(data) {
    const records = getRecords(data);
    const counts = { Low: 0, Medium: 0, High: 0 };

    // Existing API format:
    // [{ CourseName, Low, Medium, High }]
    if (records.some(item =>
        ["Low", "Medium", "High"].some(key => key in item)
    )) {
        records.forEach(item => {
            Object.keys(counts).forEach(level => {
                counts[level] += Number(item[level]) || 0;
            });
        });
        return counts;
    }

    // Individual risk record format:
    // [{ RiskLevel: "Low" }, ...]
    records.forEach(item => {
        const level = String(
            item.RiskLevel || item.risk_level || ""
        ).toLowerCase();

        if (level === "low") counts.Low++;
        if (level === "medium") counts.Medium++;
        if (level === "high") counts.High++;
    });

    return counts;
}

function riskEntries(counts) {
    return ["Low", "Medium", "High"].map(level => ({
        label: level,
        value: counts[level],
        color: COLORS[level]
    }));
}

async function loadRisk(targetId) {
    const target = document.getElementById(targetId);
    if (!target) return;

    const data = await api("/admin/ui/data/risk");
    if (data === null) return;

    const counts = normalizeRisk(data);

    renderDonut(target, riskEntries(counts), "Risk Records");
}


async function loadStudentTrend() {
    const target = document.getElementById("studentTrend");

    if (!target) return;

    try {
        const data = await api("/admin/ui/data/usage");

        if (data === null) return;

        const registrations = data.new_registrations || [];

        if (!registrations.length) {
            emptyChart(
                target,
                "No registration history available."
            );
            return;
        }

        const entries = registrations.map(item => ({
            label: item.name,
            value: Number(item.count) || 0,
            color: "#7265e8"
        }));

        renderBars(target, entries);

    } catch (error) {
        emptyChart(target, error.message);
    }
}



function deliveryEntries(data) {
    const records = getRecords(data);

    const counts = {
        Sent: 0,
        Pending: 0,
        Failed: 0
    };

    // Format returned by /api/admin/reports/delivery:
    // [{TemplateName, Sent, Pending, Failed, DeliveryRate}]
    if (records.some(item =>
        "TemplateName" in item &&
        "Sent" in item
    )) {
        records.forEach(item => {
            counts.Sent += Number(item.Sent) || 0;
            counts.Pending += Number(item.Pending) || 0;
            counts.Failed += Number(item.Failed) || 0;
        });

        return Object.entries(counts).map(([label, value]) => ({
            label,
            value,
            color: COLORS[label]
        }));
    }

    // Individual notification records.
    records.forEach(item => {
        const status = item.SentStatus;

        if (Object.prototype.hasOwnProperty.call(counts, status)) {
            counts[status]++;
        }
    });

    return Object.entries(counts).map(([label, value]) => ({
        label,
        value,
        color: COLORS[label]
    }));
}



function usageEntries(data) {
    if (!data || typeof data !== "object") {
        return [];
    }

    // Format returned by /api/admin/reports/usage.
    if (
        typeof data.total_students === "number" &&
        typeof data.active_students === "number" &&
        typeof data.courses === "number"
    ) {
        return [
            {
                label: "Total Students",
                value: data.total_students,
                color: "#7265e8"
            },
            {
                label: "Active Students",
                value: data.active_students,
                color: "#22c55e"
            },
            {
                label: "Courses",
                value: data.courses,
                color: "#f59e0b"
            }
        ];
    }

    return [];
}


async function loadReport() {
    const target = document.getElementById("reportChart");
    if (!target) return;

    if (PAGE === "risk") {
        await loadRisk("reportChart");
        return;
    }

    const data = await api(`/admin/ui/data/${PAGE}`);
    if (data === null) return;

    if (PAGE === "delivery") {
        renderDonut(
            target,
            deliveryEntries(data),
            "Notifications"
        );
    }

    if (PAGE === "usage") {
        const entries = usageEntries(data);

        if (entries.length) {
            renderBars(target, entries);
        } else {
            emptyChart(
                target,
                "The usage API does not yet return chart-ready metrics."
            );
        }
    }
}

async function loadDashboard() {
    // Independent requests: a failure in one chart
    // should not stop the other chart.
    const results = await Promise.allSettled([
        loadRisk("riskReport"),
        loadStudentTrend()
    ]);

    results.forEach((result, index) => {
        if (result.status === "rejected") {
            const target = document.getElementById(
                index === 0 ? "riskReport" : "studentTrend"
            );

            emptyChart(target, result.reason.message);
        }
    });
}

async function loadPage() {
    try {
        if (PAGE === "dashboard") {
            await loadDashboard();
            return;
        }

        if (["risk", "usage", "delivery"].includes(PAGE)) {
            const results = await Promise.allSettled([
                loadReport(),
                api(`/admin/ui/data/${PAGE}`).then(data => {
                    if (data === null) return;

                    const records = getRecords(data);

                    if (records.length) {
                        renderTable(records);
                    } else if (data && typeof data === "object") {
                        renderTable([data]);
                    } else {
                        renderTable([]);
                    }
                })
            ]);

            results.forEach(result => {
                if (result.status === "rejected") {
                    showMessage(result.reason.message);
                }
            });

            return;
        }

        const data = await api(`/admin/ui/data/${PAGE}`);
        if (data === null) return;

        if (Array.isArray(data)) {
            renderTable(data);
        } else if (data && Array.isArray(data.records)) {
            renderTable(data.records);
            if (data.message) showMessage(data.message);
        } else if (data && typeof data === "object") {
            renderTable([data]);
        } else {
            renderTable([]);
        }

    } catch (error) {
        showMessage(error.message);
    }
}

document.addEventListener("DOMContentLoaded", loadPage);


// ADMIN_LIVE_CONNECTION_V1

async function portalRequest(path, method = "GET", body = null) {

    const options = {
        method,
        credentials: "same-origin",
        headers: {"Content-Type": "application/json"}
    };

    if (body !== null) {
        options.body = JSON.stringify(body);
    }

    const response = await fetch(path, options);
    const data = await response.json();

    if (!response.ok) {
        throw new Error(
            typeof data.detail === "string"
                ? data.detail
                : JSON.stringify(data.detail || data)
        );
    }

    return data;
}


function portalElement(tag, text = "", cls = "") {

    const el = document.createElement(tag);

    el.textContent = text ?? "?";
    el.className = cls;

    return el;
}


function portalValue(value) {
    return value === null || value === undefined
        ? "?"
        : String(value);
}


async function portalDashboard() {

    const data = await portalRequest(
        "/admin/ui/data/dashboard"
    );

    const stats = document.getElementById("dashboardStats");

    if (stats) {

        stats.replaceChildren();

        const metrics = [
            ["Active Students", data.active_students,
                "Registered active students"],
            ["Courses Listed", data.courses,
                "Available courses"],
            ["Active Templates", data.active_templates,
                "Notification templates"],
            ["Pending Audit Reviews",
                data.pending_audit_reviews,
                "Requires attention"]
        ];

        metrics.forEach(([label, value, description]) => {

            const card = portalElement(
                "article", "", "stat-card"
            );

            card.append(
                portalElement("p", label.toUpperCase()),
                portalElement("strong", portalValue(value)),
                portalElement("small", description)
            );

            stats.append(card);
        });
    }

    const risk = document.getElementById("dashboardRisk");

    if (risk) {

        risk.replaceChildren();

        if (!Array.isArray(data.risk_distribution)) {

            risk.textContent =
                "Risk report unavailable or access restricted.";

        } else {

            const entries = data.risk_distribution;

            const total = entries
                .filter(x => x.name !== "NotAssessed")
                .reduce((sum, x) => sum + Number(x.count), 0);

            const colours = {
                Low: "#28a975",
                Medium: "#e8a03a",
                High: "#dc5265",
                NotAssessed: "#a5adbb"
            };

            const bar = portalElement("div");

            Object.assign(bar.style, {
                display: "flex",
                height: "12px",
                borderRadius: "6px",
                overflow: "hidden",
                background: "#edf0f5",
                margin: "16px 0"
            });

            entries
                .filter(x => x.name !== "NotAssessed")
                .forEach(row => {

                    const part = portalElement("div");

                    part.style.background = colours[row.name];

                    part.style.width =
                        total ? `${row.count / total * 100}%` : "0%";

                    bar.append(part);
                });

            risk.append(bar);

            entries.forEach(row => {

                const line = portalElement(
                    "div", "", "chart-row"
                );

                const percent = total &&
                    row.name !== "NotAssessed"
                    ? (row.count / total * 100).toFixed(1) + "%"
                    : "";

                line.append(
                    portalElement("span", row.name),
                    portalElement(
                        "strong",
                        `${row.count} ${percent}`
                    )
                );

                risk.append(line);
            });

            if (!total) {
                risk.append(
                    portalElement("p",
                        "No completed risk assessments.")
                );
            }
        }
    }

    const recent = document.getElementById("recentActivity");

    if (recent) {

        recent.replaceChildren();

        if (!Array.isArray(data.recent_activity)) {

            recent.textContent =
                "Audit access unavailable.";

        } else if (!data.recent_activity.length) {

            recent.textContent =
                "No administrative activity recorded yet.";

        } else {

            data.recent_activity.forEach(row => {

                const item = portalElement("div");

                item.style.padding = "10px 0";
                item.style.borderBottom = "1px solid #edf0f5";

                item.append(
                    portalElement(
                        "strong",
                        `${row.AdminName} ? ${row.ActionType}`
                    ),
                    portalElement(
                        "p",
                        row.AffectedRecord
                    ),
                    portalElement(
                        "small",
                        new Date(row.Timestamp).toLocaleString()
                    )
                );

                recent.append(item);
            });
        }
    }
}


function portalShowError(error) {

    const target = document.getElementById("message");

    if (target) {
        target.hidden = false;
        target.textContent = error.message;
        target.style.color = "#b42318";
    } else {
        console.error(error.message);
    }
}


async function portalInit() {

    if (typeof PAGE === "undefined") return;

    try {

        if (PAGE === "dashboard") {
            await portalDashboard();
        }

    } catch (error) {
        portalShowError(error);
    }
}

document.addEventListener("DOMContentLoaded", portalInit);
