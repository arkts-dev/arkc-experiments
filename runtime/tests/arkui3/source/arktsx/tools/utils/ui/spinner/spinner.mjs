import spinnersData from "./spinners.json" with { type: "json" }

export class Spinner {

    constructor() {
        this.animationType = spinnersData

        this.animation = ({frames, delay}) => {
            let i = 0
            return setInterval(() => {
                if (process.stdout.isTTY) {
                    process.stdout.write("\r" + frames[i++ % frames.length])
                }
            }, delay)
        }
    }

    start() {
        this.currentAnimation = this.animation(this.animationType.soccer)
    }

    stop(finish = () => {}) {
        clearInterval(this.currentAnimation)
        process.stdout.write("\n")
        finish()
    }
}