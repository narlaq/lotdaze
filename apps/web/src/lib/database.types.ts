
export type Json = string | number | boolean | null | { [key: string]: Json | undefined } | Json[]

export type Database = {
  
  "public": {
          Tables: {
            "app_setting": {
                  Row: {
                    "description": string,"key": string,"updated_at": string,"value": NonNullable<Json>
                  }
                  ComputedFields: never
                  Insert: {
                    "description": string,"key": string,"updated_at"?: string,"value": NonNullable<Json>
                  }
                  Update: {
                    "description"?: string,"key"?: string,"updated_at"?: string,"value"?: NonNullable<Json>
                  }
                  Relationships: [
                    
                  ]
                },"audit_log": {
                  Row: {
                    "audit_id": number,"changed_at": string,"changed_by": string | null,"new_row": Json | null,"old_row": Json | null,"operation": string,"row_pk": string | null,"table_name": string
                  }
                  ComputedFields: never
                  Insert: {
                    "audit_id"?: never,"changed_at"?: string,"changed_by"?: string | null,"new_row"?: Json | null,"old_row"?: Json | null,"operation": string,"row_pk"?: string | null,"table_name": string
                  }
                  Update: {
                    "audit_id"?: never,"changed_at"?: string,"changed_by"?: string | null,"new_row"?: Json | null,"old_row"?: Json | null,"operation"?: string,"row_pk"?: string | null,"table_name"?: string
                  }
                  Relationships: [
                    
                  ]
                },"bike": {
                  Row: {
                    "bike_id": string,"build_notes": string | null,"created_at": string,"is_primary": boolean,"make": string,"model": string,"model_year": number | null,"nickname": string | null,"photo_url": string | null,"rider_id": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "bike_id"?: string,"build_notes"?: string | null,"created_at"?: string,"is_primary"?: boolean,"make": string,"model": string,"model_year"?: number | null,"nickname"?: string | null,"photo_url"?: string | null,"rider_id": string,"updated_at"?: string
                  }
                  Update: {
                    "bike_id"?: string,"build_notes"?: string | null,"created_at"?: string,"is_primary"?: boolean,"make"?: string,"model"?: string,"model_year"?: number | null,"nickname"?: string | null,"photo_url"?: string | null,"rider_id"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "bike_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "bike_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "bike_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "bike_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"connection": {
                  Row: {
                    "blocked_by": string | null,"requested_at": string,"requested_by": string,"responded_at": string | null,"rider_high_id": string,"rider_low_id": string,"status": Database["public"]['Enums']["connection_status"]
                  }
                  ComputedFields: never
                  Insert: {
                    "blocked_by"?: string | null,"requested_at"?: string,"requested_by": string,"responded_at"?: string | null,"rider_high_id": string,"rider_low_id": string,"status"?: Database["public"]['Enums']["connection_status"]
                  }
                  Update: {
                    "blocked_by"?: string | null,"requested_at"?: string,"requested_by"?: string,"responded_at"?: string | null,"rider_high_id"?: string,"rider_low_id"?: string,"status"?: Database["public"]['Enums']["connection_status"]
                  }
                  Relationships: [
                    {
      foreignKeyName: "connection_blocked_by_fkey"
      columns: ["blocked_by"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "connection_blocked_by_fkey"
      columns: ["blocked_by"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "connection_blocked_by_fkey"
      columns: ["blocked_by"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "connection_blocked_by_fkey"
      columns: ["blocked_by"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "connection_requested_by_fkey"
      columns: ["requested_by"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "connection_requested_by_fkey"
      columns: ["requested_by"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "connection_requested_by_fkey"
      columns: ["requested_by"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "connection_requested_by_fkey"
      columns: ["requested_by"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "connection_rider_high_id_fkey"
      columns: ["rider_high_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "connection_rider_high_id_fkey"
      columns: ["rider_high_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "connection_rider_high_id_fkey"
      columns: ["rider_high_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "connection_rider_high_id_fkey"
      columns: ["rider_high_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "connection_rider_low_id_fkey"
      columns: ["rider_low_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "connection_rider_low_id_fkey"
      columns: ["rider_low_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "connection_rider_low_id_fkey"
      columns: ["rider_low_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "connection_rider_low_id_fkey"
      columns: ["rider_low_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"conversation": {
                  Row: {
                    "conversation_id": string,"created_at": string,"dm_high_id": string | null,"dm_low_id": string | null,"dm_status": string | null,"event_id": string | null,"hidden_at": string | null,"kind": Database["public"]['Enums']["conversation_kind"],"locked_at": string | null,"org_id": string | null,"purge_at": string | null,"purged_at": string | null,"requested_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "conversation_id"?: string,"created_at"?: string,"dm_high_id"?: string | null,"dm_low_id"?: string | null,"dm_status"?: string | null,"event_id"?: string | null,"hidden_at"?: string | null,"kind": Database["public"]['Enums']["conversation_kind"],"locked_at"?: string | null,"org_id"?: string | null,"purge_at"?: string | null,"purged_at"?: string | null,"requested_by"?: string | null
                  }
                  Update: {
                    "conversation_id"?: string,"created_at"?: string,"dm_high_id"?: string | null,"dm_low_id"?: string | null,"dm_status"?: string | null,"event_id"?: string | null,"hidden_at"?: string | null,"kind"?: Database["public"]['Enums']["conversation_kind"],"locked_at"?: string | null,"org_id"?: string | null,"purge_at"?: string | null,"purged_at"?: string | null,"requested_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "conversation_dm_high_id_fkey"
      columns: ["dm_high_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "conversation_dm_high_id_fkey"
      columns: ["dm_high_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "conversation_dm_high_id_fkey"
      columns: ["dm_high_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "conversation_dm_high_id_fkey"
      columns: ["dm_high_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "conversation_dm_low_id_fkey"
      columns: ["dm_low_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "conversation_dm_low_id_fkey"
      columns: ["dm_low_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "conversation_dm_low_id_fkey"
      columns: ["dm_low_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "conversation_dm_low_id_fkey"
      columns: ["dm_low_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "conversation_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "event"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "conversation_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_event_card"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "conversation_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_event_decorum"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "conversation_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_event_turnout"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "conversation_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_my_hosted_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "conversation_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_stats_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "conversation_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_upcoming_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "conversation_org_id_fkey"
      columns: ["org_id"]
isOneToOne: true
      referencedRelation: "org"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "conversation_org_id_fkey"
      columns: ["org_id"]
isOneToOne: true
      referencedRelation: "vw_my_orgs"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "conversation_org_id_fkey"
      columns: ["org_id"]
isOneToOne: true
      referencedRelation: "vw_org_card"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "conversation_requested_by_fkey"
      columns: ["requested_by"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "conversation_requested_by_fkey"
      columns: ["requested_by"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "conversation_requested_by_fkey"
      columns: ["requested_by"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "conversation_requested_by_fkey"
      columns: ["requested_by"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"conversation_member": {
                  Row: {
                    "conversation_id": string,"joined_at": string,"last_read_at": string | null,"left_at": string | null,"muted": boolean,"rider_id": string,"role": string
                  }
                  ComputedFields: never
                  Insert: {
                    "conversation_id": string,"joined_at"?: string,"last_read_at"?: string | null,"left_at"?: string | null,"muted"?: boolean,"rider_id": string,"role"?: string
                  }
                  Update: {
                    "conversation_id"?: string,"joined_at"?: string,"last_read_at"?: string | null,"left_at"?: string | null,"muted"?: boolean,"rider_id"?: string,"role"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "conversation_member_conversation_id_fkey"
      columns: ["conversation_id"]
isOneToOne: false
      referencedRelation: "conversation"
      referencedColumns: ["conversation_id"]
    },{
      foreignKeyName: "conversation_member_conversation_id_fkey"
      columns: ["conversation_id"]
isOneToOne: false
      referencedRelation: "vw_my_conversations"
      referencedColumns: ["conversation_id"]
    },{
      foreignKeyName: "conversation_member_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "conversation_member_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "conversation_member_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "conversation_member_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"event": {
                  Row: {
                    "area_place_id": number | null,"capacity": number | null,"chat_hide_after_days": number,"cover_url": string | null,"created_at": string,"created_by": string,"delete_reason": string | null,"deleted_at": string | null,"deleted_by": string | null,"description": string | null,"ends_at": string | null,"event_id": string,"event_type_id": number,"general_area": string,"host_org_id": string | null,"host_rider_id": string | null,"house_rules": string | null,"location_requires_rsvp": boolean,"location_reveal_at": string | null,"rsvp_closes_at": string | null,"starts_at": string,"status": Database["public"]['Enums']["event_status"],"title": string,"updated_at": string,"visibility": Database["public"]['Enums']["event_visibility"]
                  }
                  ComputedFields: never
                  Insert: {
                    "area_place_id"?: number | null,"capacity"?: number | null,"chat_hide_after_days"?: number,"cover_url"?: string | null,"created_at"?: string,"created_by": string,"delete_reason"?: string | null,"deleted_at"?: string | null,"deleted_by"?: string | null,"description"?: string | null,"ends_at"?: string | null,"event_id"?: string,"event_type_id": number,"general_area": string,"host_org_id"?: string | null,"host_rider_id"?: string | null,"house_rules"?: string | null,"location_requires_rsvp"?: boolean,"location_reveal_at"?: string | null,"rsvp_closes_at"?: string | null,"starts_at": string,"status"?: Database["public"]['Enums']["event_status"],"title": string,"updated_at"?: string,"visibility"?: Database["public"]['Enums']["event_visibility"]
                  }
                  Update: {
                    "area_place_id"?: number | null,"capacity"?: number | null,"chat_hide_after_days"?: number,"cover_url"?: string | null,"created_at"?: string,"created_by"?: string,"delete_reason"?: string | null,"deleted_at"?: string | null,"deleted_by"?: string | null,"description"?: string | null,"ends_at"?: string | null,"event_id"?: string,"event_type_id"?: number,"general_area"?: string,"host_org_id"?: string | null,"host_rider_id"?: string | null,"house_rules"?: string | null,"location_requires_rsvp"?: boolean,"location_reveal_at"?: string | null,"rsvp_closes_at"?: string | null,"starts_at"?: string,"status"?: Database["public"]['Enums']["event_status"],"title"?: string,"updated_at"?: string,"visibility"?: Database["public"]['Enums']["event_visibility"]
                  }
                  Relationships: [
                    {
      foreignKeyName: "event_area_place_id_fkey"
      columns: ["area_place_id"]
isOneToOne: false
      referencedRelation: "place"
      referencedColumns: ["place_id"]
    },{
      foreignKeyName: "event_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_deleted_by_fkey"
      columns: ["deleted_by"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_deleted_by_fkey"
      columns: ["deleted_by"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_deleted_by_fkey"
      columns: ["deleted_by"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_deleted_by_fkey"
      columns: ["deleted_by"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_event_type_id_fkey"
      columns: ["event_type_id"]
isOneToOne: false
      referencedRelation: "event_type"
      referencedColumns: ["event_type_id"]
    },{
      foreignKeyName: "event_host_org_id_fkey"
      columns: ["host_org_id"]
isOneToOne: false
      referencedRelation: "org"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "event_host_org_id_fkey"
      columns: ["host_org_id"]
isOneToOne: false
      referencedRelation: "vw_my_orgs"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "event_host_org_id_fkey"
      columns: ["host_org_id"]
isOneToOne: false
      referencedRelation: "vw_org_card"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "event_host_rider_id_fkey"
      columns: ["host_rider_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_host_rider_id_fkey"
      columns: ["host_rider_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_host_rider_id_fkey"
      columns: ["host_rider_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_host_rider_id_fkey"
      columns: ["host_rider_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"event_checkin": {
                  Row: {
                    "checked_in_at": string,"event_id": string,"rider_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "checked_in_at"?: string,"event_id": string,"rider_id": string
                  }
                  Update: {
                    "checked_in_at"?: string,"event_id"?: string,"rider_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "event_checkin_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "event"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_checkin_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_event_card"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_checkin_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_event_decorum"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_checkin_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_event_turnout"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_checkin_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_my_hosted_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_checkin_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_stats_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_checkin_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_upcoming_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_checkin_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_checkin_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_checkin_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_checkin_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"event_coordination": {
                  Row: {
                    "agency_kind": string,"agency_name": string,"contact_info": string | null,"contact_name": string | null,"contacted_on": string,"created_at": string,"escort_provided": boolean,"event_id": string,"method": string | null,"outcome_notes": string | null,"permit_number": string | null,"recorded_by": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "agency_kind"?: string,"agency_name": string,"contact_info"?: string | null,"contact_name"?: string | null,"contacted_on": string,"created_at"?: string,"escort_provided"?: boolean,"event_id": string,"method"?: string | null,"outcome_notes"?: string | null,"permit_number"?: string | null,"recorded_by": string,"updated_at"?: string
                  }
                  Update: {
                    "agency_kind"?: string,"agency_name"?: string,"contact_info"?: string | null,"contact_name"?: string | null,"contacted_on"?: string,"created_at"?: string,"escort_provided"?: boolean,"event_id"?: string,"method"?: string | null,"outcome_notes"?: string | null,"permit_number"?: string | null,"recorded_by"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "event_coordination_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "event"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_coordination_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_event_card"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_coordination_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_event_decorum"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_coordination_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_event_turnout"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_coordination_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_my_hosted_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_coordination_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_stats_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_coordination_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_upcoming_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_coordination_recorded_by_fkey"
      columns: ["recorded_by"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_coordination_recorded_by_fkey"
      columns: ["recorded_by"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_coordination_recorded_by_fkey"
      columns: ["recorded_by"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_coordination_recorded_by_fkey"
      columns: ["recorded_by"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"event_detail": {
                  Row: {
                    "event_id": string,"key": string,"updated_at": string,"value": string
                  }
                  ComputedFields: never
                  Insert: {
                    "event_id": string,"key": string,"updated_at"?: string,"value": string
                  }
                  Update: {
                    "event_id"?: string,"key"?: string,"updated_at"?: string,"value"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "event_detail_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "event"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_detail_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_event_card"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_detail_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_event_decorum"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_detail_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_event_turnout"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_detail_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_my_hosted_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_detail_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_stats_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_detail_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_upcoming_events"
      referencedColumns: ["event_id"]
    }
                  ]
                },"event_invite": {
                  Row: {
                    "created_at": string,"event_id": string,"event_invite_id": string,"invited_by": string,"invited_org_id": string | null,"invited_rider_id": string | null,"status": Database["public"]['Enums']["invite_status"]
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"event_id": string,"event_invite_id"?: string,"invited_by": string,"invited_org_id"?: string | null,"invited_rider_id"?: string | null,"status"?: Database["public"]['Enums']["invite_status"]
                  }
                  Update: {
                    "created_at"?: string,"event_id"?: string,"event_invite_id"?: string,"invited_by"?: string,"invited_org_id"?: string | null,"invited_rider_id"?: string | null,"status"?: Database["public"]['Enums']["invite_status"]
                  }
                  Relationships: [
                    {
      foreignKeyName: "event_invite_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "event"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_invite_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_event_card"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_invite_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_event_decorum"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_invite_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_event_turnout"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_invite_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_my_hosted_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_invite_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_stats_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_invite_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_upcoming_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_invite_invited_by_fkey"
      columns: ["invited_by"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_invite_invited_by_fkey"
      columns: ["invited_by"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_invite_invited_by_fkey"
      columns: ["invited_by"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_invite_invited_by_fkey"
      columns: ["invited_by"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_invite_invited_org_id_fkey"
      columns: ["invited_org_id"]
isOneToOne: false
      referencedRelation: "org"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "event_invite_invited_org_id_fkey"
      columns: ["invited_org_id"]
isOneToOne: false
      referencedRelation: "vw_my_orgs"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "event_invite_invited_org_id_fkey"
      columns: ["invited_org_id"]
isOneToOne: false
      referencedRelation: "vw_org_card"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "event_invite_invited_rider_id_fkey"
      columns: ["invited_rider_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_invite_invited_rider_id_fkey"
      columns: ["invited_rider_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_invite_invited_rider_id_fkey"
      columns: ["invited_rider_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_invite_invited_rider_id_fkey"
      columns: ["invited_rider_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"event_location": {
                  Row: {
                    "address": string | null,"event_id": string,"latitude": number | null,"longitude": number | null,"meet_notes": string | null,"place_name": string,"route_url": string | null,"spot_id": string | null,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "address"?: string | null,"event_id": string,"latitude"?: number | null,"longitude"?: number | null,"meet_notes"?: string | null,"place_name": string,"route_url"?: string | null,"spot_id"?: string | null,"updated_at"?: string
                  }
                  Update: {
                    "address"?: string | null,"event_id"?: string,"latitude"?: number | null,"longitude"?: number | null,"meet_notes"?: string | null,"place_name"?: string,"route_url"?: string | null,"spot_id"?: string | null,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "event_location_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "event"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_location_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_event_card"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_location_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_event_decorum"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_location_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_event_turnout"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_location_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_my_hosted_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_location_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_stats_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_location_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_upcoming_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_location_spot_id_fkey"
      columns: ["spot_id"]
isOneToOne: false
      referencedRelation: "spot"
      referencedColumns: ["spot_id"]
    },{
      foreignKeyName: "event_location_spot_id_fkey"
      columns: ["spot_id"]
isOneToOne: false
      referencedRelation: "vw_my_spots"
      referencedColumns: ["spot_id"]
    }
                  ]
                },"event_report": {
                  Row: {
                    "attendance_estimate": number | null,"event_id": string,"filed_at": string,"filed_by": string,"incident_count": number,"incident_summary": string | null,"lot_left_clean": boolean | null,"notes": string | null,"police_contact": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "attendance_estimate"?: number | null,"event_id": string,"filed_at"?: string,"filed_by": string,"incident_count"?: number,"incident_summary"?: string | null,"lot_left_clean"?: boolean | null,"notes"?: string | null,"police_contact"?: string,"updated_at"?: string
                  }
                  Update: {
                    "attendance_estimate"?: number | null,"event_id"?: string,"filed_at"?: string,"filed_by"?: string,"incident_count"?: number,"incident_summary"?: string | null,"lot_left_clean"?: boolean | null,"notes"?: string | null,"police_contact"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "event_report_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "event"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_report_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_event_card"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_report_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_event_decorum"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_report_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_event_turnout"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_report_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_my_hosted_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_report_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_stats_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_report_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_upcoming_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_report_filed_by_fkey"
      columns: ["filed_by"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_report_filed_by_fkey"
      columns: ["filed_by"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_report_filed_by_fkey"
      columns: ["filed_by"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_report_filed_by_fkey"
      columns: ["filed_by"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"event_role": {
                  Row: {
                    "assigned_by": string,"event_id": string,"rider_id": string,"role": string
                  }
                  ComputedFields: never
                  Insert: {
                    "assigned_by": string,"event_id": string,"rider_id": string,"role": string
                  }
                  Update: {
                    "assigned_by"?: string,"event_id"?: string,"rider_id"?: string,"role"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "event_role_assigned_by_fkey"
      columns: ["assigned_by"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_role_assigned_by_fkey"
      columns: ["assigned_by"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_role_assigned_by_fkey"
      columns: ["assigned_by"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_role_assigned_by_fkey"
      columns: ["assigned_by"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_role_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "event"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_role_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_event_card"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_role_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_event_decorum"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_role_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_event_turnout"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_role_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_my_hosted_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_role_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_stats_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_role_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_upcoming_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_role_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_role_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_role_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_role_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"event_route": {
                  Row: {
                    "created_at": string,"created_by": string,"distance_m": number,"event_id": string,"geometry": NonNullable<Json>,"name": string | null,"point_count": number,"source": string | null,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by": string,"distance_m": number,"event_id": string,"geometry": NonNullable<Json>,"name"?: string | null,"point_count": number,"source"?: string | null,"updated_at"?: string
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string,"distance_m"?: number,"event_id"?: string,"geometry"?: NonNullable<Json>,"name"?: string | null,"point_count"?: number,"source"?: string | null,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "event_route_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_route_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_route_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_route_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_route_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "event"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_route_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_event_card"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_route_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_event_decorum"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_route_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_event_turnout"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_route_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_my_hosted_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_route_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_stats_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_route_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_upcoming_events"
      referencedColumns: ["event_id"]
    }
                  ]
                },"event_rsvp": {
                  Row: {
                    "bike_id": string | null,"event_id": string,"event_rsvp_id": string,"note": string | null,"plus_ones": number,"responded_at": string,"response": Database["public"]['Enums']["rsvp_response"],"rider_id": string,"rules_acknowledged_at": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "bike_id"?: string | null,"event_id": string,"event_rsvp_id"?: string,"note"?: string | null,"plus_ones"?: number,"responded_at"?: string,"response": Database["public"]['Enums']["rsvp_response"],"rider_id": string,"rules_acknowledged_at"?: string | null
                  }
                  Update: {
                    "bike_id"?: string | null,"event_id"?: string,"event_rsvp_id"?: string,"note"?: string | null,"plus_ones"?: number,"responded_at"?: string,"response"?: Database["public"]['Enums']["rsvp_response"],"rider_id"?: string,"rules_acknowledged_at"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "event_rsvp_bike_id_fkey"
      columns: ["bike_id"]
isOneToOne: false
      referencedRelation: "bike"
      referencedColumns: ["bike_id"]
    },{
      foreignKeyName: "event_rsvp_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "event"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_rsvp_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_event_card"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_rsvp_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_event_decorum"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_rsvp_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_event_turnout"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_rsvp_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_my_hosted_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_rsvp_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_stats_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_rsvp_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_upcoming_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_rsvp_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_rsvp_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_rsvp_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_rsvp_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"event_type": {
                  Row: {
                    "blurb": string | null,"code": string,"default_house_rules": string | null,"end_label": string,"event_type_id": number,"is_moving": boolean,"jobs": (string)[],"name": string,"officials": string,"place_hint": string | null,"place_label": string,"sort_order": number,"spot_rules": string,"start_label": string,"uses_capacity": boolean,"uses_lot_permission": boolean,"uses_route": boolean
                  }
                  ComputedFields: never
                  Insert: {
                    "blurb"?: string | null,"code": string,"default_house_rules"?: string | null,"end_label"?: string,"event_type_id"?: never,"is_moving"?: boolean,"jobs"?: (string)[],"name": string,"officials"?: string,"place_hint"?: string | null,"place_label"?: string,"sort_order"?: number,"spot_rules"?: string,"start_label"?: string,"uses_capacity"?: boolean,"uses_lot_permission"?: boolean,"uses_route"?: boolean
                  }
                  Update: {
                    "blurb"?: string | null,"code"?: string,"default_house_rules"?: string | null,"end_label"?: string,"event_type_id"?: never,"is_moving"?: boolean,"jobs"?: (string)[],"name"?: string,"officials"?: string,"place_hint"?: string | null,"place_label"?: string,"sort_order"?: number,"spot_rules"?: string,"start_label"?: string,"uses_capacity"?: boolean,"uses_lot_permission"?: boolean,"uses_route"?: boolean
                  }
                  Relationships: [
                    
                  ]
                },"event_type_detail": {
                  Row: {
                    "event_type_id": number,"follows_spot": boolean,"hint": string | null,"is_required": boolean,"key": string,"kind": string,"label": string,"sort_order": number
                  }
                  ComputedFields: never
                  Insert: {
                    "event_type_id": number,"follows_spot"?: boolean,"hint"?: string | null,"is_required"?: boolean,"key": string,"kind": string,"label": string,"sort_order"?: number
                  }
                  Update: {
                    "event_type_id"?: number,"follows_spot"?: boolean,"hint"?: string | null,"is_required"?: boolean,"key"?: string,"kind"?: string,"label"?: string,"sort_order"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "event_type_detail_event_type_id_fkey"
      columns: ["event_type_id"]
isOneToOne: false
      referencedRelation: "event_type"
      referencedColumns: ["event_type_id"]
    }
                  ]
                },"event_update": {
                  Row: {
                    "body": string,"created_at": string,"event_id": string,"event_update_id": string,"posted_by": string,"update_kind": string
                  }
                  ComputedFields: never
                  Insert: {
                    "body": string,"created_at"?: string,"event_id": string,"event_update_id"?: string,"posted_by": string,"update_kind"?: string
                  }
                  Update: {
                    "body"?: string,"created_at"?: string,"event_id"?: string,"event_update_id"?: string,"posted_by"?: string,"update_kind"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "event_update_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "event"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_update_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_event_card"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_update_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_event_decorum"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_update_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_event_turnout"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_update_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_my_hosted_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_update_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_stats_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_update_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_upcoming_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_update_posted_by_fkey"
      columns: ["posted_by"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_update_posted_by_fkey"
      columns: ["posted_by"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_update_posted_by_fkey"
      columns: ["posted_by"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_update_posted_by_fkey"
      columns: ["posted_by"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"feedback": {
                  Row: {
                    "admin_note": string | null,"app_version": string | null,"body": string,"created_at": string,"device": string | null,"feedback_id": string,"kind": string,"page": string | null,"reviewed_at": string | null,"reviewed_by": string | null,"rider_id": string,"status": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "admin_note"?: string | null,"app_version"?: string | null,"body": string,"created_at"?: string,"device"?: string | null,"feedback_id"?: string,"kind": string,"page"?: string | null,"reviewed_at"?: string | null,"reviewed_by"?: string | null,"rider_id": string,"status"?: string,"updated_at"?: string
                  }
                  Update: {
                    "admin_note"?: string | null,"app_version"?: string | null,"body"?: string,"created_at"?: string,"device"?: string | null,"feedback_id"?: string,"kind"?: string,"page"?: string | null,"reviewed_at"?: string | null,"reviewed_by"?: string | null,"rider_id"?: string,"status"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "feedback_reviewed_by_fkey"
      columns: ["reviewed_by"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "feedback_reviewed_by_fkey"
      columns: ["reviewed_by"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "feedback_reviewed_by_fkey"
      columns: ["reviewed_by"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "feedback_reviewed_by_fkey"
      columns: ["reviewed_by"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "feedback_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "feedback_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "feedback_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "feedback_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"message": {
                  Row: {
                    "body": string,"conversation_id": string,"created_at": string,"deleted_at": string | null,"edited_at": string | null,"kind": string,"message_id": string,"reply_to_id": string | null,"sender_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "body": string,"conversation_id": string,"created_at"?: string,"deleted_at"?: string | null,"edited_at"?: string | null,"kind"?: string,"message_id"?: string,"reply_to_id"?: string | null,"sender_id"?: string | null
                  }
                  Update: {
                    "body"?: string,"conversation_id"?: string,"created_at"?: string,"deleted_at"?: string | null,"edited_at"?: string | null,"kind"?: string,"message_id"?: string,"reply_to_id"?: string | null,"sender_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "message_conversation_id_fkey"
      columns: ["conversation_id"]
isOneToOne: false
      referencedRelation: "conversation"
      referencedColumns: ["conversation_id"]
    },{
      foreignKeyName: "message_conversation_id_fkey"
      columns: ["conversation_id"]
isOneToOne: false
      referencedRelation: "vw_my_conversations"
      referencedColumns: ["conversation_id"]
    },{
      foreignKeyName: "message_reply_to_id_fkey"
      columns: ["reply_to_id"]
isOneToOne: false
      referencedRelation: "message"
      referencedColumns: ["message_id"]
    },{
      foreignKeyName: "message_sender_id_fkey"
      columns: ["sender_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "message_sender_id_fkey"
      columns: ["sender_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "message_sender_id_fkey"
      columns: ["sender_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "message_sender_id_fkey"
      columns: ["sender_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"notification": {
                  Row: {
                    "created_at": string,"kind": string,"notification_id": string,"payload": NonNullable<Json>,"read_at": string | null,"rider_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"kind": string,"notification_id"?: string,"payload"?: NonNullable<Json>,"read_at"?: string | null,"rider_id": string
                  }
                  Update: {
                    "created_at"?: string,"kind"?: string,"notification_id"?: string,"payload"?: NonNullable<Json>,"read_at"?: string | null,"rider_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "notification_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "notification_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "notification_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "notification_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"notification_setting": {
                  Row: {
                    "crew_chat": boolean,"dm": boolean,"event_chat": boolean,"rider_id": string,"show_preview": boolean,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "crew_chat"?: boolean,"dm"?: boolean,"event_chat"?: boolean,"rider_id": string,"show_preview"?: boolean,"updated_at"?: string
                  }
                  Update: {
                    "crew_chat"?: boolean,"dm"?: boolean,"event_chat"?: boolean,"rider_id"?: string,"show_preview"?: boolean,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "notification_setting_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: true
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "notification_setting_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: true
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "notification_setting_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: true
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "notification_setting_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: true
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"org": {
                  Row: {
                    "avatar_url": string | null,"bio": string | null,"created_at": string,"created_by": string,"home_area": string | null,"instagram": string | null,"is_listed": boolean,"join_policy": Database["public"]['Enums']["join_policy"],"name": string,"org_id": string,"org_type": string,"parent_org_id": string | null,"roster_public": boolean,"share_stats": boolean,"slug": string,"status": Database["public"]['Enums']["record_status"],"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "avatar_url"?: string | null,"bio"?: string | null,"created_at"?: string,"created_by": string,"home_area"?: string | null,"instagram"?: string | null,"is_listed"?: boolean,"join_policy"?: Database["public"]['Enums']["join_policy"],"name": string,"org_id"?: string,"org_type"?: string,"parent_org_id"?: string | null,"roster_public"?: boolean,"share_stats"?: boolean,"slug": string,"status"?: Database["public"]['Enums']["record_status"],"updated_at"?: string
                  }
                  Update: {
                    "avatar_url"?: string | null,"bio"?: string | null,"created_at"?: string,"created_by"?: string,"home_area"?: string | null,"instagram"?: string | null,"is_listed"?: boolean,"join_policy"?: Database["public"]['Enums']["join_policy"],"name"?: string,"org_id"?: string,"org_type"?: string,"parent_org_id"?: string | null,"roster_public"?: boolean,"share_stats"?: boolean,"slug"?: string,"status"?: Database["public"]['Enums']["record_status"],"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "org_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "org_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "org_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "org_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "org_parent_org_id_fkey"
      columns: ["parent_org_id"]
isOneToOne: false
      referencedRelation: "org"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "org_parent_org_id_fkey"
      columns: ["parent_org_id"]
isOneToOne: false
      referencedRelation: "vw_my_orgs"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "org_parent_org_id_fkey"
      columns: ["parent_org_id"]
isOneToOne: false
      referencedRelation: "vw_org_card"
      referencedColumns: ["org_id"]
    }
                  ]
                },"org_member": {
                  Row: {
                    "created_at": string,"invited_by": string | null,"joined_at": string | null,"org_id": string,"org_member_id": string,"rider_id": string,"role": Database["public"]['Enums']["org_role"],"show_on_profile": boolean,"status": Database["public"]['Enums']["member_status"],"title": string | null,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"invited_by"?: string | null,"joined_at"?: string | null,"org_id": string,"org_member_id"?: string,"rider_id": string,"role"?: Database["public"]['Enums']["org_role"],"show_on_profile"?: boolean,"status": Database["public"]['Enums']["member_status"],"title"?: string | null,"updated_at"?: string
                  }
                  Update: {
                    "created_at"?: string,"invited_by"?: string | null,"joined_at"?: string | null,"org_id"?: string,"org_member_id"?: string,"rider_id"?: string,"role"?: Database["public"]['Enums']["org_role"],"show_on_profile"?: boolean,"status"?: Database["public"]['Enums']["member_status"],"title"?: string | null,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "org_member_invited_by_fkey"
      columns: ["invited_by"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "org_member_invited_by_fkey"
      columns: ["invited_by"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "org_member_invited_by_fkey"
      columns: ["invited_by"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "org_member_invited_by_fkey"
      columns: ["invited_by"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "org_member_org_id_fkey"
      columns: ["org_id"]
isOneToOne: false
      referencedRelation: "org"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "org_member_org_id_fkey"
      columns: ["org_id"]
isOneToOne: false
      referencedRelation: "vw_my_orgs"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "org_member_org_id_fkey"
      columns: ["org_id"]
isOneToOne: false
      referencedRelation: "vw_org_card"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "org_member_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "org_member_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "org_member_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "org_member_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"place": {
                  Row: {
                    "latitude": number,"longitude": number,"name": string,"place_id": number,"state": string,"time_zone": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "latitude": number,"longitude": number,"name": string,"place_id"?: never,"state": string,"time_zone"?: string | null
                  }
                  Update: {
                    "latitude"?: number,"longitude"?: number,"name"?: string,"place_id"?: never,"state"?: string,"time_zone"?: string | null
                  }
                  Relationships: [
                    
                  ]
                },"platform_staff": {
                  Row: {
                    "granted_at": string,"granted_by": string | null,"rider_id": string,"role": Database["public"]['Enums']["staff_role"]
                  }
                  ComputedFields: never
                  Insert: {
                    "granted_at"?: string,"granted_by"?: string | null,"rider_id": string,"role": Database["public"]['Enums']["staff_role"]
                  }
                  Update: {
                    "granted_at"?: string,"granted_by"?: string | null,"rider_id"?: string,"role"?: Database["public"]['Enums']["staff_role"]
                  }
                  Relationships: [
                    {
      foreignKeyName: "platform_staff_granted_by_fkey"
      columns: ["granted_by"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "platform_staff_granted_by_fkey"
      columns: ["granted_by"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "platform_staff_granted_by_fkey"
      columns: ["granted_by"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "platform_staff_granted_by_fkey"
      columns: ["granted_by"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "platform_staff_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "platform_staff_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "platform_staff_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "platform_staff_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"push_send": {
                  Row: {
                    "created_at": string,"devices": number,"fail_count": number | null,"gone_count": number | null,"kind": string,"message_id": string | null,"ok_count": number | null,"processed_at": string | null,"push_send_id": number,"recipients": number,"request_id": number | null,"rider_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"devices": number,"fail_count"?: number | null,"gone_count"?: number | null,"kind": string,"message_id"?: string | null,"ok_count"?: number | null,"processed_at"?: string | null,"push_send_id"?: never,"recipients": number,"request_id"?: number | null,"rider_id"?: string | null
                  }
                  Update: {
                    "created_at"?: string,"devices"?: number,"fail_count"?: number | null,"gone_count"?: number | null,"kind"?: string,"message_id"?: string | null,"ok_count"?: number | null,"processed_at"?: string | null,"push_send_id"?: never,"recipients"?: number,"request_id"?: number | null,"rider_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "push_send_message_id_fkey"
      columns: ["message_id"]
isOneToOne: false
      referencedRelation: "message"
      referencedColumns: ["message_id"]
    },{
      foreignKeyName: "push_send_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "push_send_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "push_send_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "push_send_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"push_subscription": {
                  Row: {
                    "auth": string,"created_at": string,"device": string | null,"endpoint": string,"fail_count": number,"last_seen_at": string,"last_success_at": string | null,"p256dh": string,"push_subscription_id": string,"rider_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "auth": string,"created_at"?: string,"device"?: string | null,"endpoint": string,"fail_count"?: number,"last_seen_at"?: string,"last_success_at"?: string | null,"p256dh": string,"push_subscription_id"?: string,"rider_id": string
                  }
                  Update: {
                    "auth"?: string,"created_at"?: string,"device"?: string | null,"endpoint"?: string,"fail_count"?: number,"last_seen_at"?: string,"last_success_at"?: string | null,"p256dh"?: string,"push_subscription_id"?: string,"rider_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "push_subscription_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "push_subscription_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "push_subscription_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "push_subscription_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"report": {
                  Row: {
                    "created_at": string,"details": string | null,"reason": string,"report_id": string,"reporter_id": string,"resolution": string | null,"reviewed_at": string | null,"reviewed_by": string | null,"status": string,"target_id": string,"target_kind": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"details"?: string | null,"reason": string,"report_id"?: string,"reporter_id": string,"resolution"?: string | null,"reviewed_at"?: string | null,"reviewed_by"?: string | null,"status"?: string,"target_id": string,"target_kind": string
                  }
                  Update: {
                    "created_at"?: string,"details"?: string | null,"reason"?: string,"report_id"?: string,"reporter_id"?: string,"resolution"?: string | null,"reviewed_at"?: string | null,"reviewed_by"?: string | null,"status"?: string,"target_id"?: string,"target_kind"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "report_reporter_id_fkey"
      columns: ["reporter_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "report_reporter_id_fkey"
      columns: ["reporter_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "report_reporter_id_fkey"
      columns: ["reporter_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "report_reporter_id_fkey"
      columns: ["reporter_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "report_reviewed_by_fkey"
      columns: ["reviewed_by"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "report_reviewed_by_fkey"
      columns: ["reviewed_by"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "report_reviewed_by_fkey"
      columns: ["reviewed_by"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "report_reviewed_by_fkey"
      columns: ["reviewed_by"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"rider": {
                  Row: {
                    "age_attested_at": string | null,"auth_subject": string,"avatar_url": string | null,"bio": string | null,"created_at": string,"display_name": string | null,"handle": string,"home_area": string | null,"home_place_id": number | null,"instagram": string | null,"is_discoverable": boolean,"rider_id": string,"share_stats": boolean,"status": Database["public"]['Enums']["record_status"],"terms_accepted_at": string | null,"terms_version": string | null,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "age_attested_at"?: string | null,"auth_subject": string,"avatar_url"?: string | null,"bio"?: string | null,"created_at"?: string,"display_name"?: string | null,"handle": string,"home_area"?: string | null,"home_place_id"?: number | null,"instagram"?: string | null,"is_discoverable"?: boolean,"rider_id"?: string,"share_stats"?: boolean,"status"?: Database["public"]['Enums']["record_status"],"terms_accepted_at"?: string | null,"terms_version"?: string | null,"updated_at"?: string
                  }
                  Update: {
                    "age_attested_at"?: string | null,"auth_subject"?: string,"avatar_url"?: string | null,"bio"?: string | null,"created_at"?: string,"display_name"?: string | null,"handle"?: string,"home_area"?: string | null,"home_place_id"?: number | null,"instagram"?: string | null,"is_discoverable"?: boolean,"rider_id"?: string,"share_stats"?: boolean,"status"?: Database["public"]['Enums']["record_status"],"terms_accepted_at"?: string | null,"terms_version"?: string | null,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "rider_home_place_id_fkey"
      columns: ["home_place_id"]
isOneToOne: false
      referencedRelation: "place"
      referencedColumns: ["place_id"]
    }
                  ]
                },"rider_code": {
                  Row: {
                    "code": string,"created_at": string,"expires_at": string,"rider_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "code": string,"created_at"?: string,"expires_at": string,"rider_id": string
                  }
                  Update: {
                    "code"?: string,"created_at"?: string,"expires_at"?: string,"rider_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "rider_code_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "rider_code_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "rider_code_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "rider_code_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"rider_privacy": {
                  Row: {
                    "dm_circle": Database["public"]['Enums']["privacy_circle"],"findable": boolean,"guest_list": Database["public"]['Enums']["guest_list_visibility"],"home_circle": Database["public"]['Enums']["privacy_circle"],"profile_circle": Database["public"]['Enums']["privacy_circle"],"rider_id": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "dm_circle"?: Database["public"]['Enums']["privacy_circle"],"findable"?: boolean,"guest_list"?: Database["public"]['Enums']["guest_list_visibility"],"home_circle"?: Database["public"]['Enums']["privacy_circle"],"profile_circle"?: Database["public"]['Enums']["privacy_circle"],"rider_id": string,"updated_at"?: string
                  }
                  Update: {
                    "dm_circle"?: Database["public"]['Enums']["privacy_circle"],"findable"?: boolean,"guest_list"?: Database["public"]['Enums']["guest_list_visibility"],"home_circle"?: Database["public"]['Enums']["privacy_circle"],"profile_circle"?: Database["public"]['Enums']["privacy_circle"],"rider_id"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "rider_privacy_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: true
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "rider_privacy_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: true
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "rider_privacy_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: true
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "rider_privacy_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: true
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"rider_riding_style": {
                  Row: {
                    "rider_id": string,"riding_style_id": number
                  }
                  ComputedFields: never
                  Insert: {
                    "rider_id": string,"riding_style_id": number
                  }
                  Update: {
                    "rider_id"?: string,"riding_style_id"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "rider_riding_style_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "rider_riding_style_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "rider_riding_style_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "rider_riding_style_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "rider_riding_style_riding_style_id_fkey"
      columns: ["riding_style_id"]
isOneToOne: false
      referencedRelation: "riding_style"
      referencedColumns: ["riding_style_id"]
    }
                  ]
                },"riding_style": {
                  Row: {
                    "code": string,"name": string,"riding_style_id": number
                  }
                  ComputedFields: never
                  Insert: {
                    "code": string,"name": string,"riding_style_id"?: never
                  }
                  Update: {
                    "code"?: string,"name"?: string,"riding_style_id"?: never
                  }
                  Relationships: [
                    
                  ]
                },"spot": {
                  Row: {
                    "address": string | null,"archived_at": string | null,"created_at": string,"latitude": number | null,"longitude": number | null,"name": string,"notes": string | null,"owner_org_id": string | null,"owner_rider_id": string | null,"spot_id": string,"spot_kind": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "address"?: string | null,"archived_at"?: string | null,"created_at"?: string,"latitude"?: number | null,"longitude"?: number | null,"name": string,"notes"?: string | null,"owner_org_id"?: string | null,"owner_rider_id"?: string | null,"spot_id"?: string,"spot_kind"?: string,"updated_at"?: string
                  }
                  Update: {
                    "address"?: string | null,"archived_at"?: string | null,"created_at"?: string,"latitude"?: number | null,"longitude"?: number | null,"name"?: string,"notes"?: string | null,"owner_org_id"?: string | null,"owner_rider_id"?: string | null,"spot_id"?: string,"spot_kind"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "spot_owner_org_id_fkey"
      columns: ["owner_org_id"]
isOneToOne: false
      referencedRelation: "org"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "spot_owner_org_id_fkey"
      columns: ["owner_org_id"]
isOneToOne: false
      referencedRelation: "vw_my_orgs"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "spot_owner_org_id_fkey"
      columns: ["owner_org_id"]
isOneToOne: false
      referencedRelation: "vw_org_card"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "spot_owner_rider_id_fkey"
      columns: ["owner_rider_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "spot_owner_rider_id_fkey"
      columns: ["owner_rider_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "spot_owner_rider_id_fkey"
      columns: ["owner_rider_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "spot_owner_rider_id_fkey"
      columns: ["owner_rider_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"spot_access": {
                  Row: {
                    "access_kind": string,"created_at": string,"granted_by": string,"note": string | null,"org_id": string | null,"rider_id": string | null,"spot_access_id": string,"spot_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "access_kind": string,"created_at"?: string,"granted_by": string,"note"?: string | null,"org_id"?: string | null,"rider_id"?: string | null,"spot_access_id"?: string,"spot_id": string
                  }
                  Update: {
                    "access_kind"?: string,"created_at"?: string,"granted_by"?: string,"note"?: string | null,"org_id"?: string | null,"rider_id"?: string | null,"spot_access_id"?: string,"spot_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "spot_access_granted_by_fkey"
      columns: ["granted_by"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "spot_access_granted_by_fkey"
      columns: ["granted_by"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "spot_access_granted_by_fkey"
      columns: ["granted_by"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "spot_access_granted_by_fkey"
      columns: ["granted_by"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "spot_access_org_id_fkey"
      columns: ["org_id"]
isOneToOne: false
      referencedRelation: "org"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "spot_access_org_id_fkey"
      columns: ["org_id"]
isOneToOne: false
      referencedRelation: "vw_my_orgs"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "spot_access_org_id_fkey"
      columns: ["org_id"]
isOneToOne: false
      referencedRelation: "vw_org_card"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "spot_access_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "spot_access_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "spot_access_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "spot_access_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "spot_access_spot_id_fkey"
      columns: ["spot_id"]
isOneToOne: false
      referencedRelation: "spot"
      referencedColumns: ["spot_id"]
    },{
      foreignKeyName: "spot_access_spot_id_fkey"
      columns: ["spot_id"]
isOneToOne: false
      referencedRelation: "vw_my_spots"
      referencedColumns: ["spot_id"]
    }
                  ]
                },"spot_permission": {
                  Row: {
                    "created_at": string,"document_url": string | null,"expires_on": string | null,"granted_by_contact": string | null,"granted_by_name": string | null,"granted_on": string,"permission_type": string,"recorded_by": string,"revoked_at": string | null,"revoked_reason": string | null,"scope_notes": string | null,"spot_id": string,"spot_permission_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"document_url"?: string | null,"expires_on"?: string | null,"granted_by_contact"?: string | null,"granted_by_name"?: string | null,"granted_on": string,"permission_type": string,"recorded_by": string,"revoked_at"?: string | null,"revoked_reason"?: string | null,"scope_notes"?: string | null,"spot_id": string,"spot_permission_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "created_at"?: string,"document_url"?: string | null,"expires_on"?: string | null,"granted_by_contact"?: string | null,"granted_by_name"?: string | null,"granted_on"?: string,"permission_type"?: string,"recorded_by"?: string,"revoked_at"?: string | null,"revoked_reason"?: string | null,"scope_notes"?: string | null,"spot_id"?: string,"spot_permission_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "spot_permission_recorded_by_fkey"
      columns: ["recorded_by"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "spot_permission_recorded_by_fkey"
      columns: ["recorded_by"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "spot_permission_recorded_by_fkey"
      columns: ["recorded_by"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "spot_permission_recorded_by_fkey"
      columns: ["recorded_by"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "spot_permission_spot_id_fkey"
      columns: ["spot_id"]
isOneToOne: false
      referencedRelation: "spot"
      referencedColumns: ["spot_id"]
    },{
      foreignKeyName: "spot_permission_spot_id_fkey"
      columns: ["spot_id"]
isOneToOne: false
      referencedRelation: "vw_my_spots"
      referencedColumns: ["spot_id"]
    },{
      foreignKeyName: "spot_permission_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "spot_permission_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "spot_permission_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "spot_permission_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"staff_action": {
                  Row: {
                    "acted_at": string,"acted_by": string | null,"action": string,"after_row": Json | null,"before_row": Json | null,"reason": string | null,"report_id": string | null,"staff_action_id": string,"target_id": string,"target_kind": string,"target_label": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "acted_at"?: string,"acted_by"?: string | null,"action": string,"after_row"?: Json | null,"before_row"?: Json | null,"reason"?: string | null,"report_id"?: string | null,"staff_action_id"?: string,"target_id": string,"target_kind": string,"target_label"?: string | null
                  }
                  Update: {
                    "acted_at"?: string,"acted_by"?: string | null,"action"?: string,"after_row"?: Json | null,"before_row"?: Json | null,"reason"?: string | null,"report_id"?: string | null,"staff_action_id"?: string,"target_id"?: string,"target_kind"?: string,"target_label"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "staff_action_acted_by_fkey"
      columns: ["acted_by"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "staff_action_acted_by_fkey"
      columns: ["acted_by"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "staff_action_acted_by_fkey"
      columns: ["acted_by"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "staff_action_acted_by_fkey"
      columns: ["acted_by"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "staff_action_report_id_fkey"
      columns: ["report_id"]
isOneToOne: false
      referencedRelation: "report"
      referencedColumns: ["report_id"]
    }
                  ]
                }
          }
          Views: {
            "vw_event_attendees": {
                  Row: {
                    "avatar_url": string | null,"bike": string | null,"checked_in": boolean | null,"display_name": string | null,"event_id": string,"handle": string,"note": string | null,"plus_ones": number,"responded_at": string,"response": Database["public"]['Enums']["rsvp_response"],"rider_id": string
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "event_rsvp_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "event"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_rsvp_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_event_card"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_rsvp_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_event_decorum"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_rsvp_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_event_turnout"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_rsvp_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_my_hosted_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_rsvp_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_stats_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_rsvp_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "vw_upcoming_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "event_rsvp_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_rsvp_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_rsvp_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_rsvp_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"vw_event_card": {
                  Row: {
                    "address": string | null,"capacity": number | null,"cover_url": string | null,"description": string | null,"ends_at": string | null,"event_id": string,"event_type": string,"event_type_code": string,"general_area": string,"going_count": number | null,"host_handle": string | null,"host_org_id": string | null,"host_org_name": string | null,"host_rider_id": string | null,"house_rules": string | null,"i_can_manage": boolean | null,"latitude": number | null,"location_reveal_at": string | null,"location_visible": boolean | null,"longitude": number | null,"maybe_count": number | null,"meet_notes": string | null,"my_response": Database["public"]['Enums']["rsvp_response"] | null,"place_name": string | null,"route_url": string | null,"starts_at": string,"status": Database["public"]['Enums']["event_status"],"title": string,"visibility": Database["public"]['Enums']["event_visibility"],"waitlist_count": number | null
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "event_host_org_id_fkey"
      columns: ["host_org_id"]
isOneToOne: false
      referencedRelation: "org"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "event_host_org_id_fkey"
      columns: ["host_org_id"]
isOneToOne: false
      referencedRelation: "vw_my_orgs"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "event_host_org_id_fkey"
      columns: ["host_org_id"]
isOneToOne: false
      referencedRelation: "vw_org_card"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "event_host_rider_id_fkey"
      columns: ["host_rider_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_host_rider_id_fkey"
      columns: ["host_rider_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_host_rider_id_fkey"
      columns: ["host_rider_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_host_rider_id_fkey"
      columns: ["host_rider_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"vw_event_decorum": {
                  Row: {
                    "event_id": string,"has_house_rules": boolean | null,"i_acknowledged_rules": boolean | null,"officials_coordinated": boolean | null,"permission_status": string | null,"report_filed": boolean | null,"roles": Json | null
                  }
                  ComputedFields: never
                  Insert: {
                           "event_id"?: string | null,"has_house_rules"?: never,"i_acknowledged_rules"?: never,"officials_coordinated"?: never,"permission_status"?: never,"report_filed"?: never,"roles"?: never
                         }
                        Update: {
                           "event_id"?: string | null,"has_house_rules"?: never,"i_acknowledged_rules"?: never,"officials_coordinated"?: never,"permission_status"?: never,"report_filed"?: never,"roles"?: never
                         }
                        Relationships: [
                    
                  ]
                },"vw_event_turnout": {
                  Row: {
                    "checked_in": number | null,"event_id": string,"no_shows": number | null,"said_going": number | null,"starts_at": string,"title": string,"walk_ins": number | null
                  }
                  ComputedFields: never
                  Insert: {
                           "checked_in"?: never,"event_id"?: string | null,"no_shows"?: never,"said_going"?: never,"starts_at"?: string | null,"title"?: string | null,"walk_ins"?: never
                         }
                        Update: {
                           "checked_in"?: never,"event_id"?: string | null,"no_shows"?: never,"said_going"?: never,"starts_at"?: string | null,"title"?: string | null,"walk_ins"?: never
                         }
                        Relationships: [
                    
                  ]
                },"vw_me": {
                  Row: {
                    "age_attested_at": string | null,"avatar_url": string | null,"bio": string | null,"created_at": string,"display_name": string | null,"dm_circle": Database["public"]['Enums']["privacy_circle"] | null,"findable": boolean | null,"guest_list": Database["public"]['Enums']["guest_list_visibility"] | null,"handle": string,"home_area": string | null,"home_circle": Database["public"]['Enums']["privacy_circle"] | null,"home_place_id": number | null,"instagram": string | null,"profile_circle": Database["public"]['Enums']["privacy_circle"] | null,"rider_id": string,"share_stats": boolean,"status": Database["public"]['Enums']["record_status"],"terms_version": string | null
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "rider_home_place_id_fkey"
      columns: ["home_place_id"]
isOneToOne: false
      referencedRelation: "place"
      referencedColumns: ["place_id"]
    }
                  ]
                },"vw_my_connections": {
                  Row: {
                    "avatar_url": string | null,"display_name": string | null,"handle": string,"home_area": string | null,"relation": string | null,"requested_at": string,"responded_at": string | null,"rider_id": string,"status": Database["public"]['Enums']["connection_status"]
                  }
                  ComputedFields: never
                  Relationships: [
                    
                  ]
                },"vw_my_conversations": {
                  Row: {
                    "conversation_id": string,"disappears_at": string | null,"dm_status": string | null,"event_id": string | null,"is_incoming_request": boolean | null,"is_read_only": boolean | null,"kind": Database["public"]['Enums']["conversation_kind"],"last_message_at": string | null,"muted": boolean,"org_id": string | null,"title": string | null,"unread_count": number | null
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "conversation_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "event"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "conversation_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_event_card"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "conversation_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_event_decorum"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "conversation_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_event_turnout"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "conversation_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_my_hosted_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "conversation_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_stats_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "conversation_event_id_fkey"
      columns: ["event_id"]
isOneToOne: true
      referencedRelation: "vw_upcoming_events"
      referencedColumns: ["event_id"]
    },{
      foreignKeyName: "conversation_org_id_fkey"
      columns: ["org_id"]
isOneToOne: true
      referencedRelation: "org"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "conversation_org_id_fkey"
      columns: ["org_id"]
isOneToOne: true
      referencedRelation: "vw_my_orgs"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "conversation_org_id_fkey"
      columns: ["org_id"]
isOneToOne: true
      referencedRelation: "vw_org_card"
      referencedColumns: ["org_id"]
    }
                  ]
                },"vw_my_hosted_events": {
                  Row: {
                    "address": string | null,"capacity": number | null,"cover_url": string | null,"created_at": string,"description": string | null,"ends_at": string | null,"event_id": string,"event_type": string,"event_type_code": string,"general_area": string,"going_count": number | null,"host_handle": string | null,"host_org_id": string | null,"host_org_name": string | null,"host_rider_id": string | null,"house_rules": string | null,"i_can_manage": boolean | null,"invite_count": number | null,"last_update_at": string | null,"latitude": number | null,"location_requires_rsvp": boolean,"location_reveal_at": string | null,"location_visible": boolean | null,"longitude": number | null,"maybe_count": number | null,"meet_notes": string | null,"my_response": Database["public"]['Enums']["rsvp_response"] | null,"place_name": string | null,"route_url": string | null,"starts_at": string,"status": Database["public"]['Enums']["event_status"],"title": string,"visibility": Database["public"]['Enums']["event_visibility"],"waitlist_count": number | null
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "event_host_org_id_fkey"
      columns: ["host_org_id"]
isOneToOne: false
      referencedRelation: "org"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "event_host_org_id_fkey"
      columns: ["host_org_id"]
isOneToOne: false
      referencedRelation: "vw_my_orgs"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "event_host_org_id_fkey"
      columns: ["host_org_id"]
isOneToOne: false
      referencedRelation: "vw_org_card"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "event_host_rider_id_fkey"
      columns: ["host_rider_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_host_rider_id_fkey"
      columns: ["host_rider_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_host_rider_id_fkey"
      columns: ["host_rider_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_host_rider_id_fkey"
      columns: ["host_rider_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"vw_my_orgs": {
                  Row: {
                    "avatar_url": string | null,"home_area": string | null,"joined_at": string | null,"member_count": number | null,"membership_status": Database["public"]['Enums']["member_status"],"name": string,"org_id": string,"org_type": string,"parent_org_id": string | null,"parent_org_name": string | null,"role": Database["public"]['Enums']["org_role"],"show_on_profile": boolean,"slug": string,"title": string | null
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "org_parent_org_id_fkey"
      columns: ["parent_org_id"]
isOneToOne: false
      referencedRelation: "org"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "org_parent_org_id_fkey"
      columns: ["parent_org_id"]
isOneToOne: false
      referencedRelation: "vw_my_orgs"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "org_parent_org_id_fkey"
      columns: ["parent_org_id"]
isOneToOne: false
      referencedRelation: "vw_org_card"
      referencedColumns: ["org_id"]
    }
                  ]
                },"vw_my_spots": {
                  Row: {
                    "address": string | null,"archived_at": string | null,"expires_on": string | null,"granted_on": string | null,"i_can_host": boolean | null,"i_manage": boolean | null,"latitude": number | null,"longitude": number | null,"name": string,"notes": string | null,"owner_handle": string | null,"owner_org_id": string | null,"owner_org_name": string | null,"owner_org_slug": string | null,"owner_rider_id": string | null,"permission_status": string | null,"permission_type": string | null,"scope_notes": string | null,"shared_with_my_crews": (string)[] | null,"spot_id": string,"spot_kind": string
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "spot_owner_org_id_fkey"
      columns: ["owner_org_id"]
isOneToOne: false
      referencedRelation: "org"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "spot_owner_org_id_fkey"
      columns: ["owner_org_id"]
isOneToOne: false
      referencedRelation: "vw_my_orgs"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "spot_owner_org_id_fkey"
      columns: ["owner_org_id"]
isOneToOne: false
      referencedRelation: "vw_org_card"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "spot_owner_rider_id_fkey"
      columns: ["owner_rider_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "spot_owner_rider_id_fkey"
      columns: ["owner_rider_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "spot_owner_rider_id_fkey"
      columns: ["owner_rider_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "spot_owner_rider_id_fkey"
      columns: ["owner_rider_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"vw_org_card": {
                  Row: {
                    "avatar_url": string | null,"bio": string | null,"created_at": string,"home_area": string | null,"i_am_admin": boolean | null,"instagram": string | null,"is_listed": boolean,"join_policy": Database["public"]['Enums']["join_policy"],"member_count": number | null,"my_role": Database["public"]['Enums']["org_role"] | null,"my_status": Database["public"]['Enums']["member_status"] | null,"name": string,"org_id": string,"org_type": string,"parent_org_id": string | null,"roster_public": boolean,"slug": string
                  }
                  ComputedFields: never
                  Insert: {
                           "avatar_url"?: string | null,"bio"?: string | null,"created_at"?: string | null,"home_area"?: string | null,"i_am_admin"?: never,"instagram"?: string | null,"is_listed"?: boolean | null,"join_policy"?: Database["public"]['Enums']["join_policy"] | null,"member_count"?: never,"my_role"?: never,"my_status"?: never,"name"?: string | null,"org_id"?: string | null,"org_type"?: string | null,"parent_org_id"?: string | null,"roster_public"?: boolean | null,"slug"?: string | null
                         }
                        Update: {
                           "avatar_url"?: string | null,"bio"?: string | null,"created_at"?: string | null,"home_area"?: string | null,"i_am_admin"?: never,"instagram"?: string | null,"is_listed"?: boolean | null,"join_policy"?: Database["public"]['Enums']["join_policy"] | null,"member_count"?: never,"my_role"?: never,"my_status"?: never,"name"?: string | null,"org_id"?: string | null,"org_type"?: string | null,"parent_org_id"?: string | null,"roster_public"?: boolean | null,"slug"?: string | null
                         }
                        Relationships: [
                    {
      foreignKeyName: "org_parent_org_id_fkey"
      columns: ["parent_org_id"]
isOneToOne: false
      referencedRelation: "org"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "org_parent_org_id_fkey"
      columns: ["parent_org_id"]
isOneToOne: false
      referencedRelation: "vw_my_orgs"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "org_parent_org_id_fkey"
      columns: ["parent_org_id"]
isOneToOne: false
      referencedRelation: "vw_org_card"
      referencedColumns: ["org_id"]
    }
                  ]
                },"vw_org_roster": {
                  Row: {
                    "avatar_url": string | null,"handle": string,"joined_at": string | null,"org_id": string,"rider_id": string,"role": Database["public"]['Enums']["org_role"],"status": Database["public"]['Enums']["member_status"],"title": string | null
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "org_member_org_id_fkey"
      columns: ["org_id"]
isOneToOne: false
      referencedRelation: "org"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "org_member_org_id_fkey"
      columns: ["org_id"]
isOneToOne: false
      referencedRelation: "vw_my_orgs"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "org_member_org_id_fkey"
      columns: ["org_id"]
isOneToOne: false
      referencedRelation: "vw_org_card"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "org_member_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "org_member_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "org_member_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "org_member_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                },"vw_rider_profile": {
                  Row: {
                    "avatar_url": string | null,"bio": string | null,"crews": Json | null,"display_name": string | null,"garage": Json | null,"handle": string,"home_area": string | null,"instagram": string | null,"is_friend": boolean | null,"relation": string | null,"rider_id": string,"riding_styles": (string)[] | null,"rode_with": boolean | null
                  }
                  ComputedFields: never
                  Relationships: [
                    
                  ]
                },"vw_spot_access": {
                  Row: {
                    "access_kind": string,"created_at": string,"note": string | null,"org_id": string | null,"org_name": string | null,"org_slug": string | null,"rider_handle": string | null,"rider_id": string | null,"spot_access_id": string,"spot_id": string
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "spot_access_org_id_fkey"
      columns: ["org_id"]
isOneToOne: false
      referencedRelation: "org"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "spot_access_org_id_fkey"
      columns: ["org_id"]
isOneToOne: false
      referencedRelation: "vw_my_orgs"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "spot_access_org_id_fkey"
      columns: ["org_id"]
isOneToOne: false
      referencedRelation: "vw_org_card"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "spot_access_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "spot_access_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "spot_access_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "spot_access_rider_id_fkey"
      columns: ["rider_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "spot_access_spot_id_fkey"
      columns: ["spot_id"]
isOneToOne: false
      referencedRelation: "spot"
      referencedColumns: ["spot_id"]
    },{
      foreignKeyName: "spot_access_spot_id_fkey"
      columns: ["spot_id"]
isOneToOne: false
      referencedRelation: "vw_my_spots"
      referencedColumns: ["spot_id"]
    }
                  ]
                },"vw_stats_events": {
                  Row: {
                    "area": string | null,"attendance_estimate": number | null,"checkins": number | null,"coordinated": boolean | null,"event_id": string,"event_type_code": string,"incident_count": number,"is_moving": boolean,"lot_left_clean": boolean | null,"month": string | null,"permission_status": string | null,"police_contact": string
                  }
                  ComputedFields: never
                  Relationships: [
                    
                  ]
                },"vw_upcoming_events": {
                  Row: {
                    "address": string | null,"capacity": number | null,"cover_url": string | null,"description": string | null,"ends_at": string | null,"event_id": string,"event_type": string,"event_type_code": string,"general_area": string,"going_count": number | null,"host_handle": string | null,"host_org_id": string | null,"host_org_name": string | null,"host_rider_id": string | null,"house_rules": string | null,"i_can_manage": boolean | null,"latitude": number | null,"location_reveal_at": string | null,"location_visible": boolean | null,"longitude": number | null,"maybe_count": number | null,"meet_notes": string | null,"my_response": Database["public"]['Enums']["rsvp_response"] | null,"place_name": string | null,"route_url": string | null,"starts_at": string,"status": Database["public"]['Enums']["event_status"],"title": string,"visibility": Database["public"]['Enums']["event_visibility"],"waitlist_count": number | null
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "event_host_org_id_fkey"
      columns: ["host_org_id"]
isOneToOne: false
      referencedRelation: "org"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "event_host_org_id_fkey"
      columns: ["host_org_id"]
isOneToOne: false
      referencedRelation: "vw_my_orgs"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "event_host_org_id_fkey"
      columns: ["host_org_id"]
isOneToOne: false
      referencedRelation: "vw_org_card"
      referencedColumns: ["org_id"]
    },{
      foreignKeyName: "event_host_rider_id_fkey"
      columns: ["host_rider_id"]
isOneToOne: false
      referencedRelation: "rider"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_host_rider_id_fkey"
      columns: ["host_rider_id"]
isOneToOne: false
      referencedRelation: "vw_me"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_host_rider_id_fkey"
      columns: ["host_rider_id"]
isOneToOne: false
      referencedRelation: "vw_my_connections"
      referencedColumns: ["rider_id"]
    },{
      foreignKeyName: "event_host_rider_id_fkey"
      columns: ["host_rider_id"]
isOneToOne: false
      referencedRelation: "vw_rider_profile"
      referencedColumns: ["rider_id"]
    }
                  ]
                }
          }
          Functions: {
            "fn_admin_create":
{ Args: { "p_entity": string,"p_values": Json }; Returns: Json
                           },
"fn_admin_delete":
{ Args: { "p_entity": string,"p_id": Json,"p_reason": string }; Returns: undefined
                           },
"fn_admin_edit":
{ Args: { "p_entity": string,"p_id": Json,"p_patch": Json,"p_reason"?: string }; Returns: Json
                           },
"fn_admin_list":
{ Args: { "p_entity": string,"p_search"?: string }; Returns: {
              "id": Json,"label": string,"sub": string
            }[]
                           },
"fn_admin_record":
{ Args: { "p_entity": string,"p_id": Json }; Returns: Json
                           },
"fn_admin_review_conversation":
{ Args: { "p_conv": string,"p_reason": string }; Returns: {
              "body": string,
"conversation_id": string,
"created_at": string,
"deleted_at": string | null,
"edited_at": string | null,
"kind": string,
"message_id": string,
"reply_to_id": string | null,
"sender_id": string | null
            }[]
                          SetofOptions: {
        from: "*"
        to: "message"
        isOneToOne: false
        isSetofReturn: true
      } },
"fn_admin_rider":
{ Args: { "p_rider": string }; Returns: Json
                           },
"fn_admin_rider_search":
{ Args: { "p_search": string }; Returns: {
              "created_at": string,"display_name": string,"handle": string,"open_reports": number,"rider_id": string,"status": string
            }[]
                           },
"fn_admin_spec":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"fn_archive_spot":
{ Args: { "p_archived"?: boolean,"p_spot": string }; Returns: undefined
                           },
"fn_block_rider":
{ Args: { "p_other": string }; Returns: undefined
                           },
"fn_check_in":
{ Args: { "p_event": string }; Returns: {
              "checked_in_at": string,
"event_id": string,
"rider_id": string
            }
                          SetofOptions: {
        from: "*"
        to: "event_checkin"
        isOneToOne: true
        isSetofReturn: false
      } },
"fn_close_org":
{ Args: { "p_org": string }; Returns: undefined
                           },
"fn_create_event":
{ Args: { "p_address"?: string,"p_capacity"?: number,"p_description"?: string,"p_ends_at"?: string,"p_event_type_code": string,"p_general_area": string,"p_host_org_id"?: string,"p_house_rules"?: string,"p_latitude"?: number,"p_location_requires_rsvp"?: boolean,"p_location_reveal_at"?: string,"p_longitude"?: number,"p_meet_notes"?: string,"p_place_name"?: string,"p_publish"?: boolean,"p_route_url"?: string,"p_rsvp_closes_at"?: string,"p_spot_id"?: string,"p_starts_at": string,"p_title": string,"p_visibility"?: Database["public"]['Enums']["event_visibility"] }; Returns: {
              "area_place_id": number | null,
"capacity": number | null,
"chat_hide_after_days": number,
"cover_url": string | null,
"created_at": string,
"created_by": string,
"delete_reason": string | null,
"deleted_at": string | null,
"deleted_by": string | null,
"description": string | null,
"ends_at": string | null,
"event_id": string,
"event_type_id": number,
"general_area": string,
"host_org_id": string | null,
"host_rider_id": string | null,
"house_rules": string | null,
"location_requires_rsvp": boolean,
"location_reveal_at": string | null,
"rsvp_closes_at": string | null,
"starts_at": string,
"status": Database["public"]['Enums']["event_status"],
"title": string,
"updated_at": string,
"visibility": Database["public"]['Enums']["event_visibility"]
            }
                          SetofOptions: {
        from: "*"
        to: "event"
        isOneToOne: true
        isSetofReturn: false
      } },
"fn_create_org":
{ Args: { "p_home_area"?: string,"p_join_policy"?: Database["public"]['Enums']["join_policy"],"p_name": string,"p_org_type"?: string,"p_parent_org_id"?: string,"p_slug": string }; Returns: {
              "avatar_url": string | null,
"bio": string | null,
"created_at": string,
"created_by": string,
"home_area": string | null,
"instagram": string | null,
"is_listed": boolean,
"join_policy": Database["public"]['Enums']["join_policy"],
"name": string,
"org_id": string,
"org_type": string,
"parent_org_id": string | null,
"roster_public": boolean,
"share_stats": boolean,
"slug": string,
"status": Database["public"]['Enums']["record_status"],
"updated_at": string
            }
                          SetofOptions: {
        from: "*"
        to: "org"
        isOneToOne: true
        isSetofReturn: false
      } },
"fn_create_profile":
{ Args: { "p_accept_terms": boolean,"p_attest_18": boolean,"p_display_name"?: string,"p_handle": string,"p_home_area"?: string }; Returns: {
              "age_attested_at": string | null,
"auth_subject": string,
"avatar_url": string | null,
"bio": string | null,
"created_at": string,
"display_name": string | null,
"handle": string,
"home_area": string | null,
"home_place_id": number | null,
"instagram": string | null,
"is_discoverable": boolean,
"rider_id": string,
"share_stats": boolean,
"status": Database["public"]['Enums']["record_status"],
"terms_accepted_at": string | null,
"terms_version": string | null,
"updated_at": string
            }
                          SetofOptions: {
        from: "*"
        to: "rider"
        isOneToOne: true
        isSetofReturn: false
      } },
"fn_delete_event":
{ Args: { "p_event": string,"p_reason"?: string }; Returns: undefined
                           },
"fn_delete_message":
{ Args: { "p_message": string }; Returns: undefined
                           },
"fn_delete_spot":
{ Args: { "p_reason": string,"p_spot": string }; Returns: undefined
                           },
"fn_delete_spot_permission":
{ Args: { "p_permission": string,"p_reason": string }; Returns: undefined
                           },
"fn_event_details":
{ Args: { "p_event": string }; Returns: {
              "key": string,"kind": string,"label": string,"sort_order": number,"value": string
            }[]
                           },
"fn_event_view_as":
{ Args: { "p_at"?: string,"p_audience": string,"p_event": string }; Returns: Json
                           },
"fn_events_near":
{ Args: { "p_lat": number,"p_lng": number,"p_miles"?: number }; Returns: {
              "area_label": string,"card": Json,"distance_miles": number,"event_id": string
            }[]
                           },
"fn_events_near_home":
{ Args: { "p_miles"?: number }; Returns: {
              "area_label": string,"card": Json,"distance_miles": number,"event_id": string
            }[]
                           },
"fn_events_near_place":
{ Args: { "p_miles"?: number,"p_place_id": number }; Returns: {
              "area_label": string,"card": Json,"distance_miles": number,"event_id": string
            }[]
                           },
"fn_feedback_list":
{ Args: { "p_status"?: string }; Returns: {
              "admin_note": string,"app_version": string,"body": string,"created_at": string,"device": string,"feedback_id": string,"handle": string,"kind": string,"page": string,"reviewed_at": string,"reviewed_by_handle": string,"status": string
            }[]
                           },
"fn_file_event_report":
{ Args: { "p_attendance_estimate": number,"p_event": string,"p_incident_count"?: number,"p_incident_summary"?: string,"p_lot_left_clean"?: boolean,"p_notes"?: string,"p_police_contact"?: string }; Returns: {
              "attendance_estimate": number | null,
"event_id": string,
"filed_at": string,
"filed_by": string,
"incident_count": number,
"incident_summary": string | null,
"lot_left_clean": boolean | null,
"notes": string | null,
"police_contact": string,
"updated_at": string
            }
                          SetofOptions: {
        from: "*"
        to: "event_report"
        isOneToOne: true
        isSetofReturn: false
      } },
"fn_find_rider":
{ Args: { "p_handle": string }; Returns: {
              "avatar_url": string,"display_name": string,"handle": string,"relation": string,"rider_id": string
            }[]
                           },
"fn_invite_to_event":
{ Args: { "p_event": string,"p_org"?: string,"p_rider"?: string }; Returns: {
              "created_at": string,
"event_id": string,
"event_invite_id": string,
"invited_by": string,
"invited_org_id": string | null,
"invited_rider_id": string | null,
"status": Database["public"]['Enums']["invite_status"]
            }
                          SetofOptions: {
        from: "*"
        to: "event_invite"
        isOneToOne: true
        isSetofReturn: false
      } },
"fn_invite_to_org":
{ Args: { "p_org": string,"p_rider": string }; Returns: {
              "created_at": string,
"invited_by": string | null,
"joined_at": string | null,
"org_id": string,
"org_member_id": string,
"rider_id": string,
"role": Database["public"]['Enums']["org_role"],
"show_on_profile": boolean,
"status": Database["public"]['Enums']["member_status"],
"title": string | null,
"updated_at": string
            }
                          SetofOptions: {
        from: "*"
        to: "org_member"
        isOneToOne: true
        isSetofReturn: false
      } },
"fn_join_org":
{ Args: { "p_org": string }; Returns: {
              "created_at": string,
"invited_by": string | null,
"joined_at": string | null,
"org_id": string,
"org_member_id": string,
"rider_id": string,
"role": Database["public"]['Enums']["org_role"],
"show_on_profile": boolean,
"status": Database["public"]['Enums']["member_status"],
"title": string | null,
"updated_at": string
            }
                          SetofOptions: {
        from: "*"
        to: "org_member"
        isOneToOne: true
        isSetofReturn: false
      } },
"fn_leave_org":
{ Args: { "p_org": string }; Returns: undefined
                           },
"fn_mark_read":
{ Args: { "p_conv": string }; Returns: undefined
                           },
"fn_moderate":
{ Args: { "p_action": string,"p_reason": string,"p_report"?: string,"p_target_id": string,"p_target_kind": string }; Returns: undefined
                           },
"fn_moderator_read_chat":
{ Args: { "p_conv": string,"p_reason": string }; Returns: {
              "body": string,"created_at": string,"deleted_at": string,"edited_at": string,"kind": string,"message_id": string,"sender_handle": string
            }[]
                           },
"fn_my_rider_code":
{ Args: Record<PropertyKey, never>; Returns: {
              "code": string,"expires_at": string
            }[]
                           },
"fn_my_staff":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"fn_my_status":
{ Args: Record<PropertyKey, never>; Returns: {
              "reason": string,"since": string,"status": string
            }[]
                           },
"fn_notification_settings":
{ Args: Record<PropertyKey, never>; Returns: {
              "crew_chat": boolean,"dm": boolean,"event_chat": boolean,"push_ready": boolean,"show_preview": boolean
            }[]
                           },
"fn_pbs_answer_migration":
{ Args: { "p_confirm": boolean,"p_migration": string }; Returns: undefined
                           },
"fn_pbs_award":
{ Args: { "p_award": string }; Returns: {
              "accomplishment": string,"accomplishment_code": string,"accomplishment_description": string,"accomplishment_number": number,"area": string,"award_id": string,"can_edit": boolean,"evidence_guidance": string,"evidence_kind": string,"evidence_url": string,"holder_code": string,"holder_name": string,"i_am_staff": boolean,"i_witnessed": boolean,"is_capstone": boolean,"is_mine": boolean,"last_edited_at": string,"logged_at": string,"note": string,"open_challenges": number,"performed_at": string,"performed_on": string,"serial": string,"stage": string,"stamped_on": string,"vibe": string,"vibe_color": string,"witness_block": string,"witness_count": number,"witnesses": Json,"witnesses_required": number
            }[]
                           },
"fn_pbs_cancel_migration":
{ Args: { "p_migration": string }; Returns: undefined
                           },
"fn_pbs_catalog":
{ Args: Record<PropertyKey, never>; Returns: {
              "available_from": string,"available_until": string,"code": string,"description": string,"evidence_guidance": string,"is_capstone": boolean,"kind": string,"name": string,"number": number,"season_label": string,"vibe": string,"vibe_code": string,"vibe_color": string,"vibe_description": string
            }[]
                           },
"fn_pbs_challenge":
{ Args: { "p_award": string,"p_evidence_url"?: string,"p_reason": string }; Returns: string
                           },
"fn_pbs_challenge_washer":
{ Args: { "p_evidence_url"?: string,"p_reason": string,"p_serial": string }; Returns: string
                           },
"fn_pbs_challenges":
{ Args: { "p_open_only"?: boolean }; Returns: {
              "accomplishment": string,"accomplishment_number": number,"award_id": string,"challenge_id": string,"created_at": string,"evidence_url": string,"holder_code": string,"holder_name": string,"raised_by_handle": string,"reason": string,"ruled_at": string,"ruled_by_handle": string,"ruling": string,"serial": string,"stage": string,"status": string
            }[]
                           },
"fn_pbs_claim_holder":
{ Args: { "p_claim_code": string,"p_public_code": string }; Returns: string
                           },
"fn_pbs_create_my_holder":
{ Args: { "p_display_name": string }; Returns: {
              "holder_id": string,"public_code": string
            }[]
                           },
"fn_pbs_decide_migration":
{ Args: { "p_approve": boolean,"p_migration": string,"p_note": string }; Returns: undefined
                           },
"fn_pbs_edit_award":
{ Args: { "p_accomplishment_code": string,"p_area"?: string,"p_award": string,"p_evidence_kind"?: string,"p_evidence_url"?: string,"p_note"?: string,"p_performed_at": string }; Returns: undefined
                           },
"fn_pbs_grant_role":
{ Args: { "p_grant"?: boolean,"p_rider": string,"p_role": string }; Returns: undefined
                           },
"fn_pbs_holder_stack":
{ Args: { "p_holder_code": string }; Returns: {
              "accomplishment": string,"accomplishment_code": string,"accomplishment_description": string,"accomplishment_number": number,"area": string,"evidence_guidance": string,"holder_name": string,"is_capstone": boolean,"performed_at": string,"performed_on": string,"photo_path": string,"serial": string,"stamped_at": string,"stamped_on": string,"stamper_initials": string,"vibe": string,"vibe_code": string,"vibe_color": string,"witness_count": number
            }[]
                           },
"fn_pbs_ledger_head":
{ Args: Record<PropertyKey, never>; Returns: {
              "entry_hash": string,"recorded_at": string,"seq": number
            }[]
                           },
"fn_pbs_log_award":
{ Args: { "p_accomplishment_code": string,"p_area"?: string,"p_event_id"?: string,"p_evidence_kind"?: string,"p_evidence_url"?: string,"p_for_holder_code"?: string,"p_note"?: string,"p_performed_at": string }; Returns: string
                           },
"fn_pbs_me":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"fn_pbs_moves_to_decide":
{ Args: Record<PropertyKey, never>; Returns: {
              "can_approve": boolean,"eligible_at": string,"from_handle": string,"holder_code": string,"holder_name": string,"i_am_party": boolean,"migration_id": string,"requested_at": string,"to_handle": string,"witness_code": string,"witness_name": string,"witness_statement": string
            }[]
                           },
"fn_pbs_my_awards":
{ Args: Record<PropertyKey, never>; Returns: {
              "accomplishment": string,"accomplishment_code": string,"accomplishment_number": number,"area": string,"award_id": string,"is_capstone": boolean,"open_challenges": number,"performed_at": string,"performed_on": string,"serial": string,"stage": string,"stamped_on": string,"vibe": string,"vibe_color": string,"witness_count": number,"witnesses_required": number
            }[]
                           },
"fn_pbs_rename_my_holder":
{ Args: { "p_display_name": string }; Returns: undefined
                           },
"fn_pbs_request_migration":
{ Args: { "p_holder_code": string,"p_method": string,"p_witness_code"?: string,"p_witness_statement"?: string }; Returns: string
                           },
"fn_pbs_rule_challenge":
{ Args: { "p_challenge": string,"p_ruling": string,"p_uphold": boolean }; Returns: undefined
                           },
"fn_pbs_set_role":
{ Args: { "p_grant"?: boolean,"p_handle": string,"p_role": string }; Returns: undefined
                           },
"fn_pbs_set_washer_photo":
{ Args: { "p_kind": string,"p_path"?: string,"p_serial": string }; Returns: undefined
                           },
"fn_pbs_staff_create_holder":
{ Args: { "p_display_name": string }; Returns: {
              "claim_code": string,"holder_id": string,"public_code": string
            }[]
                           },
"fn_pbs_staff_list":
{ Args: Record<PropertyKey, never>; Returns: {
              "display_name": string,"granted_at": string,"granted_by_handle": string,"handle": string,"is_me": boolean,"role": string
            }[]
                           },
"fn_pbs_staff_record_witness":
{ Args: { "p_award": string,"p_statement": string,"p_witness_code": string }; Returns: undefined
                           },
"fn_pbs_stamp":
{ Args: { "p_award": string,"p_initials"?: string,"p_material"?: string,"p_serial": string,"p_stamped_on"?: string }; Returns: string
                           },
"fn_pbs_stamp_defaults":
{ Args: Record<PropertyKey, never>; Returns: {
              "initials": string,"next_serial": string,"today": string
            }[]
                           },
"fn_pbs_stamp_queue":
{ Args: Record<PropertyKey, never>; Returns: {
              "accomplishment": string,"accomplishment_number": number,"area": string,"award_id": string,"evidence_kind": string,"holder_code": string,"holder_name": string,"is_mine": boolean,"logged_at": string,"open_challenges": number,"performed_on": string,"stage": string,"vibe": string,"vibe_color": string,"witness_count": number,"witnesses_required": number
            }[]
                           },
"fn_pbs_upsert_accomplishment":
{ Args: { "p_available_from"?: string,"p_available_until"?: string,"p_capstone"?: boolean,"p_code": string,"p_description"?: string,"p_evidence_guidance"?: string,"p_kind"?: string,"p_min_witnesses"?: number,"p_name": string,"p_number"?: number,"p_season_label"?: string,"p_sort"?: number,"p_status"?: string,"p_vibe_code": string }; Returns: undefined
                           },
"fn_pbs_upsert_vibe":
{ Args: { "p_code": string,"p_color"?: string,"p_description"?: string,"p_name": string,"p_sort"?: number }; Returns: undefined
                           },
"fn_pbs_verify_ledger":
{ Args: Record<PropertyKey, never>; Returns: {
              "entries": number,"first_bad_seq": number,"ok": boolean
            }[]
                           },
"fn_pbs_verify_washer":
{ Args: { "p_serial": string }; Returns: {
              "accomplishment": string,"accomplishment_code": string,"area": string,"holder_code": string,"holder_name": string,"performed_at": string,"serial": string,"stamped_at": string,"status": string,"vibe": string,"voided_at": string,"witness_count": number
            }[]
                           },
"fn_pbs_washer":
{ Args: { "p_serial": string }; Returns: {
              "accomplishment": string,"accomplishment_code": string,"accomplishment_description": string,"accomplishment_number": number,"area": string,"engraved_photo_at": string,"engraved_photo_path": string,"evidence_guidance": string,"holder_code": string,"holder_name": string,"is_capstone": boolean,"material": string,"performed_at": string,"performed_on": string,"serial": string,"stamped_at": string,"stamped_on": string,"stamped_photo_at": string,"stamped_photo_path": string,"stamper_initials": string,"status": string,"vibe": string,"vibe_code": string,"vibe_color": string,"voided_at": string,"witness_count": number
            }[]
                           },
"fn_pbs_washer_photo_rights":
{ Args: { "p_serial": string }; Returns: {
              "can_engraved": boolean,"can_stamped": boolean,"serial": string
            }[]
                           },
"fn_pbs_witness":
{ Args: { "p_award": string,"p_statement"?: string }; Returns: undefined
                           },
"fn_peek_rider_code":
{ Args: { "p_code": string }; Returns: {
              "avatar_url": string,"display_name": string,"handle": string,"relation": string,"rider_id": string
            }[]
                           },
"fn_platform_staff_list":
{ Args: Record<PropertyKey, never>; Returns: {
              "granted_at": string,"granted_by_handle": string,"handle": string,"is_me": boolean,"rider_id": string,"role": string
            }[]
                           },
"fn_post_event_update":
{ Args: { "p_body": string,"p_event": string,"p_kind"?: string }; Returns: {
              "body": string,
"created_at": string,
"event_id": string,
"event_update_id": string,
"posted_by": string,
"update_kind": string
            }
                          SetofOptions: {
        from: "*"
        to: "event_update"
        isOneToOne: true
        isSetofReturn: false
      } },
"fn_public_stats":
{ Args: { "p_area"?: string,"p_from"?: string,"p_to"?: string }; Returns: {
              "area": string,"checked_in_on_app": number,"events": number,"fixed_spot_events": number,"headcount": number,"incident_free_events": number,"incidents": number,"left_clean_pct": number,"month": string,"officials_coordinated_pct": number,"permission_confirmed_pct": number,"police_contacts": Json,"ride_outs": number
            }[]
                           },
"fn_push_devices":
{ Args: Record<PropertyKey, never>; Returns: {
              "created_at": string,"device": string,"endpoint": string,"last_success_at": string,"push_subscription_id": string
            }[]
                           },
"fn_push_remove_device":
{ Args: { "p_device": string }; Returns: undefined
                           },
"fn_push_subscribe":
{ Args: { "p_auth": string,"p_device"?: string,"p_endpoint": string,"p_p256dh": string }; Returns: string
                           },
"fn_push_test":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"fn_push_unsubscribe":
{ Args: { "p_endpoint": string }; Returns: undefined
                           },
"fn_record_spot_permission":
{ Args: { "p_document_url"?: string,"p_expires_on"?: string,"p_granted_by_contact"?: string,"p_granted_by_name"?: string,"p_granted_on"?: string,"p_permission_type": string,"p_scope_notes"?: string,"p_spot": string }; Returns: {
              "created_at": string,
"document_url": string | null,
"expires_on": string | null,
"granted_by_contact": string | null,
"granted_by_name": string | null,
"granted_on": string,
"permission_type": string,
"recorded_by": string,
"revoked_at": string | null,
"revoked_reason": string | null,
"scope_notes": string | null,
"spot_id": string,
"spot_permission_id": string,
"updated_at": string,
"updated_by": string | null
            }
                          SetofOptions: {
        from: "*"
        to: "spot_permission"
        isOneToOne: true
        isSetofReturn: false
      } },
"fn_redeem_rider_code":
{ Args: { "p_code": string }; Returns: {
              "blocked_by": string | null,
"requested_at": string,
"requested_by": string,
"responded_at": string | null,
"rider_high_id": string,
"rider_low_id": string,
"status": Database["public"]['Enums']["connection_status"]
            }
                          SetofOptions: {
        from: "*"
        to: "connection"
        isOneToOne: true
        isSetofReturn: false
      } },
"fn_remove_connection":
{ Args: { "p_other": string }; Returns: undefined
                           },
"fn_remove_event_route":
{ Args: { "p_event": string }; Returns: undefined
                           },
"fn_remove_member":
{ Args: { "p_ban"?: boolean,"p_org": string,"p_rider": string }; Returns: undefined
                           },
"fn_remove_spot_access":
{ Args: { "p_access": string }; Returns: undefined
                           },
"fn_report":
{ Args: { "p_details"?: string,"p_reason": string,"p_target_id": string,"p_target_kind": string }; Returns: {
              "created_at": string,
"details": string | null,
"reason": string,
"report_id": string,
"reporter_id": string,
"resolution": string | null,
"reviewed_at": string | null,
"reviewed_by": string | null,
"status": string,
"target_id": string,
"target_kind": string
            }
                          SetofOptions: {
        from: "*"
        to: "report"
        isOneToOne: true
        isSetofReturn: false
      } },
"fn_reports":
{ Args: { "p_open_only"?: boolean }; Returns: {
              "author_handle": string,"author_id": string,"author_status": string,"conversation_id": string,"created_at": string,"details": string,"reason": string,"report_id": string,"reporter_handle": string,"reports_on_target": number,"resolution": string,"reviewed_at": string,"reviewed_by_handle": string,"status": string,"target_id": string,"target_kind": string,"target_label": string,"target_path": string,"target_state": string
            }[]
                           },
"fn_request_connection":
{ Args: { "p_other": string }; Returns: {
              "blocked_by": string | null,
"requested_at": string,
"requested_by": string,
"responded_at": string | null,
"rider_high_id": string,
"rider_low_id": string,
"status": Database["public"]['Enums']["connection_status"]
            }
                          SetofOptions: {
        from: "*"
        to: "connection"
        isOneToOne: true
        isSetofReturn: false
      } },
"fn_respond_connection":
{ Args: { "p_accept": boolean,"p_other": string }; Returns: {
              "blocked_by": string | null,
"requested_at": string,
"requested_by": string,
"responded_at": string | null,
"rider_high_id": string,
"rider_low_id": string,
"status": Database["public"]['Enums']["connection_status"]
            }
                          SetofOptions: {
        from: "*"
        to: "connection"
        isOneToOne: true
        isSetofReturn: false
      } },
"fn_respond_dm_request":
{ Args: { "p_accept": boolean,"p_conv": string }; Returns: {
              "conversation_id": string,
"created_at": string,
"dm_high_id": string | null,
"dm_low_id": string | null,
"dm_status": string | null,
"event_id": string | null,
"hidden_at": string | null,
"kind": Database["public"]['Enums']["conversation_kind"],
"locked_at": string | null,
"org_id": string | null,
"purge_at": string | null,
"purged_at": string | null,
"requested_by": string | null
            }
                          SetofOptions: {
        from: "*"
        to: "conversation"
        isOneToOne: true
        isSetofReturn: false
      } },
"fn_review_feedback":
{ Args: { "p_feedback": string,"p_note"?: string,"p_status": string }; Returns: undefined
                           },
"fn_review_join_request":
{ Args: { "p_approve": boolean,"p_org": string,"p_rider": string }; Returns: {
              "created_at": string,
"invited_by": string | null,
"joined_at": string | null,
"org_id": string,
"org_member_id": string,
"rider_id": string,
"role": Database["public"]['Enums']["org_role"],
"show_on_profile": boolean,
"status": Database["public"]['Enums']["member_status"],
"title": string | null,
"updated_at": string
            }
                          SetofOptions: {
        from: "*"
        to: "org_member"
        isOneToOne: true
        isSetofReturn: false
      } },
"fn_review_report":
{ Args: { "p_report": string,"p_resolution": string,"p_status": string }; Returns: {
              "created_at": string,
"details": string | null,
"reason": string,
"report_id": string,
"reporter_id": string,
"resolution": string | null,
"reviewed_at": string | null,
"reviewed_by": string | null,
"status": string,
"target_id": string,
"target_kind": string
            }
                          SetofOptions: {
        from: "*"
        to: "report"
        isOneToOne: true
        isSetofReturn: false
      } },
"fn_revoke_event_invite":
{ Args: { "p_invite": string }; Returns: undefined
                           },
"fn_revoke_spot_permission":
{ Args: { "p_permission": string,"p_reason"?: string }; Returns: undefined
                           },
"fn_rider_propers":
{ Args: { "p_rider": string }; Returns: {
              "accomplishment": string,"accomplishment_code": string,"holder_code": string,"kind": string,"season_label": string,"serial": string,"stamped_at": string,"vibe": string
            }[]
                           },
"fn_rode_with_suggestions":
{ Args: { "p_days"?: number }; Returns: {
              "avatar_url": string,"display_name": string,"event_id": string,"event_title": string,"handle": string,"last_rode": string,"rider_id": string
            }[]
                           },
"fn_save_spot":
{ Args: { "p_address"?: string,"p_latitude"?: number,"p_longitude"?: number,"p_name": string,"p_notes"?: string,"p_owner_org"?: string,"p_spot"?: string,"p_spot_kind"?: string }; Returns: {
              "address": string | null,
"archived_at": string | null,
"created_at": string,
"latitude": number | null,
"longitude": number | null,
"name": string,
"notes": string | null,
"owner_org_id": string | null,
"owner_rider_id": string | null,
"spot_id": string,
"spot_kind": string,
"updated_at": string
            }
                          SetofOptions: {
        from: "*"
        to: "spot"
        isOneToOne: true
        isSetofReturn: false
      } },
"fn_search_orgs":
{ Args: { "p_limit"?: number,"p_query"?: string,"p_type"?: string }; Returns: {
              "avatar_url": string,"bio": string,"friends_in": number,"home_area": string,"join_policy": string,"member_count": number,"my_status": string,"name": string,"org_id": string,"org_type": string,"slug": string
            }[]
                           },
"fn_search_places":
{ Args: { "p_limit"?: number,"p_query": string,"p_state"?: string }; Returns: {
              "label": string,"name": string,"place_id": number,"state": string
            }[]
                           },
"fn_search_riders":
{ Args: { "p_limit"?: number,"p_query": string }; Returns: {
              "avatar_url": string,"display_name": string,"handle": string,"relation": string,"rider_id": string
            }[]
                           },
"fn_send_feedback":
{ Args: { "p_app_version"?: string,"p_body": string,"p_device"?: string,"p_kind": string,"p_page"?: string }; Returns: string
                           },
"fn_send_message":
{ Args: { "p_body": string,"p_conv": string,"p_kind"?: string,"p_reply_to"?: string }; Returns: {
              "body": string,
"conversation_id": string,
"created_at": string,
"deleted_at": string | null,
"edited_at": string | null,
"kind": string,
"message_id": string,
"reply_to_id": string | null,
"sender_id": string | null
            }
                          SetofOptions: {
        from: "*"
        to: "message"
        isOneToOne: true
        isSetofReturn: false
      } },
"fn_set_event_details":
{ Args: { "p_details": Json,"p_event": string }; Returns: undefined
                           },
"fn_set_event_role":
{ Args: { "p_assign"?: boolean,"p_event": string,"p_handle": string,"p_role": string }; Returns: undefined
                           },
"fn_set_event_route":
{ Args: { "p_event": string,"p_geometry": Json,"p_name"?: string,"p_source"?: string }; Returns: {
              "created_at": string,
"created_by": string,
"distance_m": number,
"event_id": string,
"geometry": NonNullable<Json>,
"name": string | null,
"point_count": number,
"source": string | null,
"updated_at": string
            }
                          SetofOptions: {
        from: "*"
        to: "event_route"
        isOneToOne: true
        isSetofReturn: false
      } },
"fn_set_member_role":
{ Args: { "p_org": string,"p_rider": string,"p_role": Database["public"]['Enums']["org_role"] }; Returns: {
              "created_at": string,
"invited_by": string | null,
"joined_at": string | null,
"org_id": string,
"org_member_id": string,
"rider_id": string,
"role": Database["public"]['Enums']["org_role"],
"show_on_profile": boolean,
"status": Database["public"]['Enums']["member_status"],
"title": string | null,
"updated_at": string
            }
                          SetofOptions: {
        from: "*"
        to: "org_member"
        isOneToOne: true
        isSetofReturn: false
      } },
"fn_set_muted":
{ Args: { "p_conv": string,"p_muted": boolean }; Returns: undefined
                           },
"fn_set_my_stats_sharing":
{ Args: { "p_share": boolean }; Returns: undefined
                           },
"fn_set_notification_settings":
{ Args: { "p_crew_chat"?: boolean,"p_dm"?: boolean,"p_event_chat"?: boolean,"p_show_preview"?: boolean }; Returns: undefined
                           },
"fn_set_org_stats_sharing":
{ Args: { "p_org": string,"p_share": boolean }; Returns: undefined
                           },
"fn_set_platform_role":
{ Args: { "p_grant"?: boolean,"p_handle": string,"p_role": string }; Returns: undefined
                           },
"fn_set_spot_host":
{ Args: { "p_allowed"?: boolean,"p_rider": string,"p_spot": string }; Returns: undefined
                           },
"fn_share_spot":
{ Args: { "p_note"?: string,"p_org"?: string,"p_rider"?: string,"p_spot": string }; Returns: {
              "access_kind": string,
"created_at": string,
"granted_by": string,
"note": string | null,
"org_id": string | null,
"rider_id": string | null,
"spot_access_id": string,
"spot_id": string
            }
                          SetofOptions: {
        from: "*"
        to: "spot_access"
        isOneToOne: true
        isSetofReturn: false
      } },
"fn_show_crew_on_profile":
{ Args: { "p_org": string,"p_show": boolean }; Returns: undefined
                           },
"fn_staff_actions":
{ Args: { "p_target_id"?: string,"p_target_kind"?: string }; Returns: {
              "acted_at": string,"acted_by_handle": string,"action": string,"after_row": Json,"before_row": Json,"reason": string,"report_id": string,"staff_action_id": string,"target_id": string,"target_kind": string,"target_label": string
            }[]
                           },
"fn_start_dm":
{ Args: { "p_other": string }; Returns: {
              "conversation_id": string,
"created_at": string,
"dm_high_id": string | null,
"dm_low_id": string | null,
"dm_status": string | null,
"event_id": string | null,
"hidden_at": string | null,
"kind": Database["public"]['Enums']["conversation_kind"],
"locked_at": string | null,
"org_id": string | null,
"purge_at": string | null,
"purged_at": string | null,
"requested_by": string | null
            }
                          SetofOptions: {
        from: "*"
        to: "conversation"
        isOneToOne: true
        isSetofReturn: false
      } },
"fn_submit_rsvp":
{ Args: { "p_ack_rules"?: boolean,"p_bike_id"?: string,"p_event": string,"p_note"?: string,"p_plus_ones"?: number,"p_response": Database["public"]['Enums']["rsvp_response"] }; Returns: {
              "bike_id": string | null,
"event_id": string,
"event_rsvp_id": string,
"note": string | null,
"plus_ones": number,
"responded_at": string,
"response": Database["public"]['Enums']["rsvp_response"],
"rider_id": string,
"rules_acknowledged_at": string | null
            }
                          SetofOptions: {
        from: "*"
        to: "event_rsvp"
        isOneToOne: true
        isSetofReturn: false
      } },
"fn_track_record":
{ Args: { "p_host_org"?: string,"p_host_rider"?: string }; Returns: {
              "events_completed": number,"incident_free": number,"left_clean_pct": number,"permission_confirmed_pct": number,"total_headcount": number
            }[]
                           },
"fn_unblock_rider":
{ Args: { "p_other": string }; Returns: undefined
                           },
"fn_update_event":
{ Args: { "p_changes": Json,"p_event": string }; Returns: {
              "area_place_id": number | null,
"capacity": number | null,
"chat_hide_after_days": number,
"cover_url": string | null,
"created_at": string,
"created_by": string,
"delete_reason": string | null,
"deleted_at": string | null,
"deleted_by": string | null,
"description": string | null,
"ends_at": string | null,
"event_id": string,
"event_type_id": number,
"general_area": string,
"host_org_id": string | null,
"host_rider_id": string | null,
"house_rules": string | null,
"location_requires_rsvp": boolean,
"location_reveal_at": string | null,
"rsvp_closes_at": string | null,
"starts_at": string,
"status": Database["public"]['Enums']["event_status"],
"title": string,
"updated_at": string,
"visibility": Database["public"]['Enums']["event_visibility"]
            }
                          SetofOptions: {
        from: "*"
        to: "event"
        isOneToOne: true
        isSetofReturn: false
      } },
"fn_update_spot_permission":
{ Args: { "p_changes": Json,"p_permission": string }; Returns: {
              "created_at": string,
"document_url": string | null,
"expires_on": string | null,
"granted_by_contact": string | null,
"granted_by_name": string | null,
"granted_on": string,
"permission_type": string,
"recorded_by": string,
"revoked_at": string | null,
"revoked_reason": string | null,
"scope_notes": string | null,
"spot_id": string,
"spot_permission_id": string,
"updated_at": string,
"updated_by": string | null
            }
                          SetofOptions: {
        from: "*"
        to: "spot_permission"
        isOneToOne: true
        isSetofReturn: false
      } },
"show_limit":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"show_trgm":
{ Args: { "": string }; Returns: (string)[]
                           }
          }
          Enums: {
            "connection_status": "pending"|"accepted"|"declined"|"blocked","conversation_kind": "event"|"crew"|"dm","event_status": "draft"|"scheduled"|"live"|"completed"|"canceled"|"postponed","event_visibility": "public"|"friends"|"org"|"invite_only","guest_list_visibility": "everyone"|"friends"|"host","invite_status": "sent"|"accepted"|"declined"|"revoked","join_policy": "open"|"request"|"invite_only","member_status": "requested"|"invited"|"active"|"left"|"removed"|"banned","org_role": "owner"|"admin"|"member","privacy_circle": "everyone"|"rode_with"|"friends","record_status": "active"|"suspended"|"deleted","rsvp_response": "going"|"maybe"|"not_going"|"waitlist","staff_role": "app_admin"|"moderator"
          }
          CompositeTypes: {
            [_ in never]: never
          }
        }
}

type DatabaseWithoutInternals = Omit<Database, '__InternalSupabase'>

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
  ? (DefaultSchema["Tables"] & DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
      Row: infer R
    }
    ? R
    : never
  : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
  ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
      Insert: infer I
    }
    ? I
    : never
  : never

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
  ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
      Update: infer U
    }
    ? U
    : never
  : never

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never = never
> = DefaultSchemaEnumNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
  ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
  : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never = never
> = PublicCompositeTypeNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
  ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
  : never

export const Constants = {
  "public": {
          Enums: {
            "connection_status": ["pending", "accepted", "declined", "blocked"],"conversation_kind": ["event", "crew", "dm"],"event_status": ["draft", "scheduled", "live", "completed", "canceled", "postponed"],"event_visibility": ["public", "friends", "org", "invite_only"],"guest_list_visibility": ["everyone", "friends", "host"],"invite_status": ["sent", "accepted", "declined", "revoked"],"join_policy": ["open", "request", "invite_only"],"member_status": ["requested", "invited", "active", "left", "removed", "banned"],"org_role": ["owner", "admin", "member"],"privacy_circle": ["everyone", "rode_with", "friends"],"record_status": ["active", "suspended", "deleted"],"rsvp_response": ["going", "maybe", "not_going", "waitlist"],"staff_role": ["app_admin", "moderator"]
          }
        }
} as const
