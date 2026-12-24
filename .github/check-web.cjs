// Exercise the built site's actual controls without a deployment or a server.
const { chromium } = require("playwright-core")
const { realpathSync } = require("node:fs")
const { join, sep } = require("node:path")

const actions = {
    "cape-solis": ["Show Nightfall", "Show Sunset"],
    "field-notes": ["Hide cover", "Show cover"],
    "landscape": ["Pause", "Play"],
    "orbit-studio": ["Next palette", "02 · Lagoon"],
    "pelagia": ["Pause", "Play"],
    "ui-basics": ["Press me", "Pressed 1×"],
}

async function check(app, site, executablePath) {
    const [action, result] = actions[app]
    const root = realpathSync(site)
    const browser = await chromium.launch({
        executablePath,
        chromiumSandbox: true,
        args: ["--enable-gpu", "--use-angle=vulkan", "--enable-features=Vulkan",
            "--disable-vulkan-surface", "--enable-unsafe-webgpu"],
    })
    try {
        const page = await browser.newPage({ viewport: { width: 1280, height: 900 }, serviceWorkers: "block" })
        const origin = "http://127.0.0.1"
        await page.route("**/*", async route => {
            const url = new URL(route.request().url())
            if (url.origin !== origin) return route.abort()
            let file
            try {
                file = realpathSync(join(root, url.pathname === "/" ? "index.html" : decodeURIComponent(url.pathname)))
            } catch {
                return route.fulfill({ status: 404 })
            }
            if (!file.startsWith(root + sep)) return route.abort()
            return route.fulfill({ path: file })
        })
        page.on("pageerror", error => console.error(error.message))
        await page.goto(origin)
        try {
            await page.locator("main:not([hidden])").waitFor({ state: "attached" })
            const button = page.getByRole("button", { name: action, exact: true })
            const changed = page.getByText(result, { exact: true })
            if (await changed.count()) throw new Error("Expected a transition to " + result)
            await button.press("Enter", { timeout: 5000 })
            await changed.waitFor({ state: "attached", timeout: 5000 })
        } catch (error) {
            console.error(await page.locator("aside, main button, main span").allTextContents())
            throw error
        }
        console.log(app, action, "→", result)
    } finally {
        await browser.close()
    }
}
check(...process.argv.slice(2)).catch(error => {
    console.error(error)
    process.exitCode = 1
})
