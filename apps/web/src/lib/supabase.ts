// The one Supabase client the whole app uses. Every call it makes goes through the database's own
// access rules (RLS), so the app can't see or change anything the signed-in rider isn't allowed to.
import { createClient } from '@supabase/supabase-js'
import type { Database } from './database.types'

const url = import.meta.env.VITE_SUPABASE_URL as string | undefined
const anonKey = import.meta.env.VITE_SUPABASE_ANON_KEY as string | undefined

if (!url || !anonKey) {
  throw new Error('Missing VITE_SUPABASE_URL / VITE_SUPABASE_ANON_KEY — copy apps/web/.env.example to .env.local')
}

/** The public (anon) key. Not secret: it ships in the app. Sent with washer photo uploads so the
 *  Worker can call the database as the signed-in rider (worker/washers.ts). */
export const supabaseAnonKey = anonKey

export const supabase = createClient<Database>(url, anonKey, {
  auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true }
})

export type Tables<T extends keyof Database['public']['Tables']> = Database['public']['Tables'][T]['Row']
export type Views<T extends keyof Database['public']['Views']> = Database['public']['Views'][T]['Row']
export type RsvpResponse = Database['public']['Enums']['rsvp_response']
export type EventCard = Views<'vw_event_card'>
