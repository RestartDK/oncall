/**
 * ElevenLabs service for generating signed URLs for the Agents Platform
 * 
 * Uses the ElevenLabs Conversational AI API to get short-lived signed WebSocket URLs
 * that the browser can use to connect directly to ElevenLabs without exposing the API key.
 */

const ELEVENLABS_API_BASE = 'https://api.elevenlabs.io'

interface SignedUrlResponse {
  signed_url: string
}

/**
 * Fetches a signed URL from ElevenLabs for browser WebSocket connections.
 * The signed URL is short-lived and allows the browser to connect to ElevenLabs
 * without the API key being exposed client-side.
 */
export async function getSignedUrl(): Promise<string> {
  const apiKey = process.env.ELEVENLABS_API_KEY
  const agentId = process.env.ELEVENLABS_AGENT_ID

  if (!apiKey) {
    console.error('[ElevenLabs] Missing ELEVENLABS_API_KEY')
    throw new Error('ELEVENLABS_API_KEY environment variable is required')
  }

  if (!agentId) {
    console.error('[ElevenLabs] Missing ELEVENLABS_AGENT_ID')
    throw new Error('ELEVENLABS_AGENT_ID environment variable is required')
  }

  const url = `${ELEVENLABS_API_BASE}/v1/convai/conversation/get-signed-url?agent_id=${agentId}`
  const response = await fetch(url, {
    method: 'GET',
    headers: {
      'xi-api-key': apiKey,
    },
  })

  if (!response.ok) {
    const errorText = await response.text()
    throw new Error(`ElevenLabs API error: ${response.status} - ${errorText}`)
  }

  const data = (await response.json()) as SignedUrlResponse
  return data.signed_url
}
