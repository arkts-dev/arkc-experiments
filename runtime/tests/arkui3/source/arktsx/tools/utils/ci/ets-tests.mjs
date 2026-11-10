import { Http } from "../http.mjs"

const projectUrl = process.env.CI_PROJECT_URL
const branchName = process.env.CI_COMMIT_REF_SLUG
const pipelineId = process.env.CI_PIPELINE_ID
const author = process.env.CI_COMMIT_AUTHOR

const groupId = process.env.TELEGRAM_GROUP_ID
const botToken = process.env.TELEGRAM_BOT_TOKEN
if (!groupId || !botToken) {
  console.error("Empty notification data")
}

const [userId, threadId] = groupId?.split("_") ?? ['', '']
const status = ['success', 'failed', 'canceled']

function getStatusMessage() {
  let result = ""
  const args = process.argv.slice(2)
  args.forEach((value) => {
    if (status.includes(value.trim())) {
      result += '\n' + (value.trim() === 'success' ? `✅` : `❌`)
    } else if (value.includes(';')) {
      result += `  ${value.split(';').join('\n')}\n`
    } else {
      result += `  ${value}\n`
    }
  })
  return result
}

async function send() {
  if (!groupId || !botToken) {
    return
  }

  const message = `#ets-tests\n${ getStatusMessage()}\n\nURL: ${projectUrl}/pipelines/${pipelineId}/\nBranch: ${branchName}\nAuthor: ${author}`

  await Http.httpPost(`https://api.telegram.org/bot${botToken}/sendMessage`, {
    message_thread_id: threadId,
    chat_id: userId,
    disable_web_page_preview: 1,
    text: message
  })
}

send()
