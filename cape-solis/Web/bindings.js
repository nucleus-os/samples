export function bind(signal) {
    const key = "nucleus.cape-solis.trail-note"
    globalThis.capeSolis = {
        read() {
            try {
                return localStorage.getItem(key) ?? ""
            } catch {
                return null
            }
        },
        write(text) {
            try {
                if (text) localStorage.setItem(key, text)
                else localStorage.removeItem(key)
                return true
            } catch {
                return false
            }
        },
    }
    signal.addEventListener("abort", () => { delete globalThis.capeSolis }, { once: true })
}
