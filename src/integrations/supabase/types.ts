// Generated from supabase/migrations (schema: portal). The hosted generator only emits `public`,
// so regenerate from a local database with the migrations applied (supabase/tests/run.sh builds one):
//   npx supabase gen types typescript --db-url postgresql://postgres:postgres@localhost:5432/portal_test --schema portal > src/integrations/supabase/types.ts

export type Json = string | number | boolean | null | { [key: string]: Json | undefined } | Json[];

export type Database = {
  portal: {
    Tables: {
      access_requests: {
        Row: {
          created_at: string;
          decided_at: string | null;
          decided_by: string | null;
          id: string;
          note: string | null;
          order_email: string | null;
          person_id: string;
          status: string;
          ticket: Database["portal"]["Enums"]["role"];
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          decided_at?: string | null;
          decided_by?: string | null;
          id?: string;
          note?: string | null;
          order_email?: string | null;
          person_id: string;
          status?: string;
          ticket: Database["portal"]["Enums"]["role"];
        };
        Update: {
          created_at?: string;
          decided_at?: string | null;
          decided_by?: string | null;
          id?: string;
          note?: string | null;
          order_email?: string | null;
          person_id?: string;
          status?: string;
          ticket?: Database["portal"]["Enums"]["role"];
        };
        Relationships: [
          {
            foreignKeyName: "access_requests_decided_by_fkey";
            columns: ["decided_by"];
            isOneToOne: false;
            referencedRelation: "people";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "access_requests_person_id_fkey";
            columns: ["person_id"];
            isOneToOne: false;
            referencedRelation: "people";
            referencedColumns: ["id"];
          },
        ];
      };
      audit_log: {
        Row: {
          action: string;
          actor_id: string | null;
          created_at: string;
          detail: NonNullable<Json>;
          id: number;
          person_id: string | null;
        };
        ComputedFields: never;
        Insert: {
          action: string;
          actor_id?: string | null;
          created_at?: string;
          detail?: NonNullable<Json>;
          id?: never;
          person_id?: string | null;
        };
        Update: {
          action?: string;
          actor_id?: string | null;
          created_at?: string;
          detail?: NonNullable<Json>;
          id?: never;
          person_id?: string | null;
        };
        Relationships: [
          {
            foreignKeyName: "audit_log_actor_id_fkey";
            columns: ["actor_id"];
            isOneToOne: false;
            referencedRelation: "people";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "audit_log_person_id_fkey";
            columns: ["person_id"];
            isOneToOne: false;
            referencedRelation: "people";
            referencedColumns: ["id"];
          },
        ];
      };
      bevy_tickets: {
        Row: {
          attendee_id: string;
          claimed_actor: string | null;
          claimed_at: string | null;
          claimed_auto: boolean;
          claimed_by: string | null;
          event_id: number;
          first_name: string | null;
          first_seen_at: string;
          gone_at: string | null;
          last_name: string | null;
          last_seen_at: string;
          masked_email: string | null;
          registered_at: string | null;
          released_at: string | null;
          ticket_title: string | null;
        };
        ComputedFields: never;
        Insert: {
          attendee_id: string;
          claimed_actor?: string | null;
          claimed_at?: string | null;
          claimed_auto?: boolean;
          claimed_by?: string | null;
          event_id: number;
          first_name?: string | null;
          first_seen_at?: string;
          gone_at?: string | null;
          last_name?: string | null;
          last_seen_at?: string;
          masked_email?: string | null;
          registered_at?: string | null;
          released_at?: string | null;
          ticket_title?: string | null;
        };
        Update: {
          attendee_id?: string;
          claimed_actor?: string | null;
          claimed_at?: string | null;
          claimed_auto?: boolean;
          claimed_by?: string | null;
          event_id?: number;
          first_name?: string | null;
          first_seen_at?: string;
          gone_at?: string | null;
          last_name?: string | null;
          last_seen_at?: string;
          masked_email?: string | null;
          registered_at?: string | null;
          released_at?: string | null;
          ticket_title?: string | null;
        };
        Relationships: [
          {
            foreignKeyName: "bevy_tickets_claimed_actor_fkey";
            columns: ["claimed_actor"];
            isOneToOne: false;
            referencedRelation: "people";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "bevy_tickets_claimed_by_fkey";
            columns: ["claimed_by"];
            isOneToOne: false;
            referencedRelation: "people";
            referencedColumns: ["id"];
          },
        ];
      };
      entitlements: {
        Row: {
          granted_at: string;
          granted_by: string | null;
          id: string;
          person_id: string;
          revoked_at: string | null;
          role: Database["portal"]["Enums"]["role"];
          source: Database["portal"]["Enums"]["entitlement_source"];
          source_ref: string | null;
        };
        ComputedFields: never;
        Insert: {
          granted_at?: string;
          granted_by?: string | null;
          id?: string;
          person_id: string;
          revoked_at?: string | null;
          role: Database["portal"]["Enums"]["role"];
          source: Database["portal"]["Enums"]["entitlement_source"];
          source_ref?: string | null;
        };
        Update: {
          granted_at?: string;
          granted_by?: string | null;
          id?: string;
          person_id?: string;
          revoked_at?: string | null;
          role?: Database["portal"]["Enums"]["role"];
          source?: Database["portal"]["Enums"]["entitlement_source"];
          source_ref?: string | null;
        };
        Relationships: [
          {
            foreignKeyName: "entitlements_granted_by_fkey";
            columns: ["granted_by"];
            isOneToOne: false;
            referencedRelation: "people";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "entitlements_person_id_fkey";
            columns: ["person_id"];
            isOneToOne: false;
            referencedRelation: "people";
            referencedColumns: ["id"];
          },
        ];
      };
      introductions: {
        Row: {
          created_at: string;
          match_id: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          match_id: string;
        };
        Update: {
          created_at?: string;
          match_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: "introductions_match_id_fkey";
            columns: ["match_id"];
            isOneToOne: true;
            referencedRelation: "matches";
            referencedColumns: ["id"];
          },
        ];
      };
      matches: {
        Row: {
          categories: string[];
          created_at: string;
          decided_at: string | null;
          id: string;
          person_id: string;
          provider_id: string;
          requested_at: string | null;
          status: Database["portal"]["Enums"]["match_status"];
        };
        ComputedFields: never;
        Insert: {
          categories: string[];
          created_at?: string;
          decided_at?: string | null;
          id?: string;
          person_id: string;
          provider_id: string;
          requested_at?: string | null;
          status?: Database["portal"]["Enums"]["match_status"];
        };
        Update: {
          categories?: string[];
          created_at?: string;
          decided_at?: string | null;
          id?: string;
          person_id?: string;
          provider_id?: string;
          requested_at?: string | null;
          status?: Database["portal"]["Enums"]["match_status"];
        };
        Relationships: [
          {
            foreignKeyName: "matches_person_id_fkey";
            columns: ["person_id"];
            isOneToOne: false;
            referencedRelation: "people";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "matches_provider_id_fkey";
            columns: ["provider_id"];
            isOneToOne: false;
            referencedRelation: "providers";
            referencedColumns: ["id"];
          },
        ];
      };
      memberships: {
        Row: {
          approved_by: string | null;
          created_at: string;
          is_primary: boolean;
          org_id: string;
          person_id: string;
          title: string | null;
        };
        ComputedFields: never;
        Insert: {
          approved_by?: string | null;
          created_at?: string;
          is_primary?: boolean;
          org_id: string;
          person_id: string;
          title?: string | null;
        };
        Update: {
          approved_by?: string | null;
          created_at?: string;
          is_primary?: boolean;
          org_id?: string;
          person_id?: string;
          title?: string | null;
        };
        Relationships: [
          {
            foreignKeyName: "memberships_approved_by_fkey";
            columns: ["approved_by"];
            isOneToOne: false;
            referencedRelation: "people";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "memberships_org_id_fkey";
            columns: ["org_id"];
            isOneToOne: false;
            referencedRelation: "organizations";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "memberships_person_id_fkey";
            columns: ["person_id"];
            isOneToOne: false;
            referencedRelation: "people";
            referencedColumns: ["id"];
          },
        ];
      };
      organizations: {
        Row: {
          airtable_record_id: string | null;
          created_at: string;
          description: string | null;
          differentiation: string | null;
          id: string;
          is_demo: boolean;
          kind: Database["portal"]["Enums"]["org_kind"];
          name: string;
          sectors: string[];
          stage: string | null;
          updated_at: string;
          website_url: string | null;
        };
        ComputedFields: never;
        Insert: {
          airtable_record_id?: string | null;
          created_at?: string;
          description?: string | null;
          differentiation?: string | null;
          id?: string;
          is_demo?: boolean;
          kind: Database["portal"]["Enums"]["org_kind"];
          name: string;
          sectors?: string[];
          stage?: string | null;
          updated_at?: string;
          website_url?: string | null;
        };
        Update: {
          airtable_record_id?: string | null;
          created_at?: string;
          description?: string | null;
          differentiation?: string | null;
          id?: string;
          is_demo?: boolean;
          kind?: Database["portal"]["Enums"]["org_kind"];
          name?: string;
          sectors?: string[];
          stage?: string | null;
          updated_at?: string;
          website_url?: string | null;
        };
        Relationships: [];
      };
      people: {
        Row: {
          airtable_record_id: string | null;
          auth_user_id: string | null;
          created_at: string;
          email: string;
          exploring_idea: boolean;
          expo_opt_in: boolean;
          first_name: string | null;
          id: string;
          is_demo: boolean;
          last_name: string | null;
          linkedin_url: string | null;
          one_liner: string | null;
          phone: string | null;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          airtable_record_id?: string | null;
          auth_user_id?: string | null;
          created_at?: string;
          email: string;
          exploring_idea?: boolean;
          expo_opt_in?: boolean;
          first_name?: string | null;
          id?: string;
          is_demo?: boolean;
          last_name?: string | null;
          linkedin_url?: string | null;
          one_liner?: string | null;
          phone?: string | null;
          updated_at?: string;
        };
        Update: {
          airtable_record_id?: string | null;
          auth_user_id?: string | null;
          created_at?: string;
          email?: string;
          exploring_idea?: boolean;
          expo_opt_in?: boolean;
          first_name?: string | null;
          id?: string;
          is_demo?: boolean;
          last_name?: string | null;
          linkedin_url?: string | null;
          one_liner?: string | null;
          phone?: string | null;
          updated_at?: string;
        };
        Relationships: [];
      };
      person_categories: {
        Row: {
          category: string;
          created_at: string;
          person_id: string;
        };
        ComputedFields: never;
        Insert: {
          category: string;
          created_at?: string;
          person_id: string;
        };
        Update: {
          category?: string;
          created_at?: string;
          person_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: "person_categories_category_fkey";
            columns: ["category"];
            isOneToOne: false;
            referencedRelation: "support_categories";
            referencedColumns: ["slug"];
          },
          {
            foreignKeyName: "person_categories_person_id_fkey";
            columns: ["person_id"];
            isOneToOne: false;
            referencedRelation: "people";
            referencedColumns: ["id"];
          },
        ];
      };
      provider_categories: {
        Row: {
          category: string;
          provider_id: string;
        };
        ComputedFields: never;
        Insert: {
          category: string;
          provider_id: string;
        };
        Update: {
          category?: string;
          provider_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: "provider_categories_category_fkey";
            columns: ["category"];
            isOneToOne: false;
            referencedRelation: "support_categories";
            referencedColumns: ["slug"];
          },
          {
            foreignKeyName: "provider_categories_provider_id_fkey";
            columns: ["provider_id"];
            isOneToOne: false;
            referencedRelation: "providers";
            referencedColumns: ["id"];
          },
        ];
      };
      provider_invoices: {
        Row: {
          level: Database["portal"]["Enums"]["provider_level"];
          provider_id: string;
          said_paid_at: string | null;
          sent_at: string;
          sent_by: string | null;
        };
        ComputedFields: never;
        Insert: {
          level: Database["portal"]["Enums"]["provider_level"];
          provider_id: string;
          said_paid_at?: string | null;
          sent_at?: string;
          sent_by?: string | null;
        };
        Update: {
          level?: Database["portal"]["Enums"]["provider_level"];
          provider_id?: string;
          said_paid_at?: string | null;
          sent_at?: string;
          sent_by?: string | null;
        };
        Relationships: [
          {
            foreignKeyName: "provider_invoices_provider_id_fkey";
            columns: ["provider_id"];
            isOneToOne: true;
            referencedRelation: "providers";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "provider_invoices_sent_by_fkey";
            columns: ["sent_by"];
            isOneToOne: false;
            referencedRelation: "people";
            referencedColumns: ["id"];
          },
        ];
      };
      provider_payment_emails: {
        Row: {
          email: string;
          provider_id: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          email: string;
          provider_id: string;
          updated_at?: string;
        };
        Update: {
          email?: string;
          provider_id?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "provider_payment_emails_provider_id_fkey";
            columns: ["provider_id"];
            isOneToOne: true;
            referencedRelation: "providers";
            referencedColumns: ["id"];
          },
        ];
      };
      provider_payments: {
        Row: {
          email: string;
          first_name: string | null;
          id: string;
          imported_at: string;
          imported_by: string | null;
          last_name: string | null;
          source: Database["portal"]["Enums"]["entitlement_source"];
          source_ref: string;
          ticket: string | null;
        };
        ComputedFields: never;
        Insert: {
          email: string;
          first_name?: string | null;
          id?: string;
          imported_at?: string;
          imported_by?: string | null;
          last_name?: string | null;
          source?: Database["portal"]["Enums"]["entitlement_source"];
          source_ref: string;
          ticket?: string | null;
        };
        Update: {
          email?: string;
          first_name?: string | null;
          id?: string;
          imported_at?: string;
          imported_by?: string | null;
          last_name?: string | null;
          source?: Database["portal"]["Enums"]["entitlement_source"];
          source_ref?: string;
          ticket?: string | null;
        };
        Relationships: [
          {
            foreignKeyName: "provider_payments_imported_by_fkey";
            columns: ["imported_by"];
            isOneToOne: false;
            referencedRelation: "people";
            referencedColumns: ["id"];
          },
        ];
      };
      provider_suggestions: {
        Row: {
          author_id: string | null;
          contact: string | null;
          created_at: string;
          id: string;
          outcome: string;
          provider_name: string;
          service_used: string;
        };
        ComputedFields: never;
        Insert: {
          author_id?: string | null;
          contact?: string | null;
          created_at?: string;
          id?: string;
          outcome: string;
          provider_name: string;
          service_used: string;
        };
        Update: {
          author_id?: string | null;
          contact?: string | null;
          created_at?: string;
          id?: string;
          outcome?: string;
          provider_name?: string;
          service_used?: string;
        };
        Relationships: [
          {
            foreignKeyName: "provider_suggestions_author_id_fkey";
            columns: ["author_id"];
            isOneToOne: false;
            referencedRelation: "people";
            referencedColumns: ["id"];
          },
        ];
      };
      providers: {
        Row: {
          capacity_confirmed: boolean;
          consultation_details: string | null;
          created_at: string;
          id: string;
          level: Database["portal"]["Enums"]["provider_level"];
          link_url: string;
          offers_free_consultation: boolean;
          org_id: string;
          person_id: string;
          proof_points: string | null;
          published_at: string | null;
          what_we_do: string;
          who_we_serve: string;
        };
        ComputedFields: never;
        Insert: {
          capacity_confirmed?: boolean;
          consultation_details?: string | null;
          created_at?: string;
          id?: string;
          level: Database["portal"]["Enums"]["provider_level"];
          link_url: string;
          offers_free_consultation?: boolean;
          org_id: string;
          person_id: string;
          proof_points?: string | null;
          published_at?: string | null;
          what_we_do: string;
          who_we_serve: string;
        };
        Update: {
          capacity_confirmed?: boolean;
          consultation_details?: string | null;
          created_at?: string;
          id?: string;
          level?: Database["portal"]["Enums"]["provider_level"];
          link_url?: string;
          offers_free_consultation?: boolean;
          org_id?: string;
          person_id?: string;
          proof_points?: string | null;
          published_at?: string | null;
          what_we_do?: string;
          who_we_serve?: string;
        };
        Relationships: [
          {
            foreignKeyName: "providers_org_id_fkey";
            columns: ["org_id"];
            isOneToOne: false;
            referencedRelation: "organizations";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "providers_person_id_fkey";
            columns: ["person_id"];
            isOneToOne: false;
            referencedRelation: "people";
            referencedColumns: ["id"];
          },
        ];
      };
      recommendations: {
        Row: {
          author_id: string;
          created_at: string;
          id: string;
          outcome: string;
          provider_id: string;
          service_used: string;
        };
        ComputedFields: never;
        Insert: {
          author_id: string;
          created_at?: string;
          id?: string;
          outcome: string;
          provider_id: string;
          service_used: string;
        };
        Update: {
          author_id?: string;
          created_at?: string;
          id?: string;
          outcome?: string;
          provider_id?: string;
          service_used?: string;
        };
        Relationships: [
          {
            foreignKeyName: "recommendations_author_id_fkey";
            columns: ["author_id"];
            isOneToOne: false;
            referencedRelation: "people";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "recommendations_provider_id_fkey";
            columns: ["provider_id"];
            isOneToOne: false;
            referencedRelation: "providers";
            referencedColumns: ["id"];
          },
        ];
      };
      settings: {
        Row: {
          key: string;
          value: NonNullable<Json>;
        };
        ComputedFields: never;
        Insert: {
          key: string;
          value: NonNullable<Json>;
        };
        Update: {
          key?: string;
          value?: NonNullable<Json>;
        };
        Relationships: [];
      };
      support_categories: {
        Row: {
          active: boolean;
          airtable_label: string | null;
          label: string;
          slug: string;
          sort: number;
        };
        ComputedFields: never;
        Insert: {
          active?: boolean;
          airtable_label?: string | null;
          label: string;
          slug: string;
          sort?: number;
        };
        Update: {
          active?: boolean;
          airtable_label?: string | null;
          label?: string;
          slug?: string;
          sort?: number;
        };
        Relationships: [];
      };
    };
    Views: {
      [_ in never]: never;
    };
    Functions: {
      admin_bevy_matches: {
        Args: Record<PropertyKey, never>;
        Returns: {
          attendee_id: string;
          kind: string;
          masked_email: string;
          name_match: boolean;
          person_email: string;
          person_id: string;
          person_name: string;
          provider_id: string;
          registered_at: string;
          request_id: string;
          ticket_name: string;
          ticket_title: string;
          via: string;
        }[];
      };
      admin_bevy_status: {
        Args: Record<PropertyKey, never>;
        Returns: {
          last_error: string;
          last_run_at: string;
          last_run_ok: boolean;
          last_success_at: string;
          tickets: number;
          unclaimed: number;
        }[];
      };
      admin_bevy_unmatched_listings: {
        Args: Record<PropertyKey, never>;
        Returns: {
          attendee_id: string;
          kind: string;
          masked_email: string;
          registered_at: string;
          ticket_name: string;
          ticket_title: string;
        }[];
      };
      admin_claim_bevy_ticket: {
        Args: { p_person: string; p_role?: Database["portal"]["Enums"]["role"]; p_ticket: string };
        Returns: string;
      };
      admin_decide_access_request: {
        Args: {
          p_approve: boolean;
          p_request: string;
          p_role?: Database["portal"]["Enums"]["role"];
        };
        Returns: undefined;
      };
      admin_email_lists: {
        Args: Record<PropertyKey, never>;
        Returns: {
          error: string;
          in_resend: number;
          key: string;
          name: string;
          people: number;
          ready: boolean;
        }[];
      };
      admin_email_sends: {
        Args: Record<PropertyKey, never>;
        Returns: {
          created_at: string;
          error: string;
          id: string;
          is_test: boolean;
          list_name: string;
          recipients: number;
          sender: string;
          status: string;
          subject: string;
        }[];
      };
      admin_email_sync_status: {
        Args: Record<PropertyKey, never>;
        Returns: {
          failing: number;
          last_error: string;
          last_run_at: string;
          last_run_ok: boolean;
          last_success_at: string;
          pending: number;
        }[];
      };
      admin_grant_role: {
        Args: { p_person: string; p_role: Database["portal"]["Enums"]["role"] };
        Returns: string;
      };
      admin_release_bevy_ticket: { Args: { p_ticket: string }; Returns: undefined };
      admin_reset_demo: { Args: Record<PropertyKey, never>; Returns: Json };
      admin_revoke_entitlement: { Args: { p_entitlement: string }; Returns: undefined };
      admin_send_email: {
        Args: { p_body: string; p_list: string; p_subject: string; p_test: boolean };
        Returns: string;
      };
      admin_set_expo_close: { Args: { p_at: string }; Returns: undefined };
      admin_set_listing_invoice: {
        Args: { p_provider: string; p_status: string };
        Returns: undefined;
      };
      admin_set_membership: {
        Args: { p_member: boolean; p_org: string; p_person: string };
        Returns: undefined;
      };
      admin_set_provider_published: {
        Args: { p_provider: string; p_published: boolean };
        Returns: string;
      };
      admin_set_provider_ticket_url: { Args: { p_url: string }; Returns: undefined };
      admin_sync_email_lists: { Args: Record<PropertyKey, never>; Returns: boolean };
      admin_sync_status: {
        Args: Record<PropertyKey, never>;
        Returns: {
          failed_lookups_24h: number;
          failures_since_success: number;
          last_error: string;
          last_run_at: string;
          last_run_ok: boolean;
          last_success_at: string;
        }[];
      };
      can_browse_directory: { Args: Record<PropertyKey, never>; Returns: boolean };
      claim_my_bevy_ticket: { Args: Record<PropertyKey, never>; Returns: number };
      expo_is_open: { Args: Record<PropertyKey, never>; Returns: boolean };
      mark_my_invoice_paid: { Args: Record<PropertyKey, never>; Returns: string };
      my_introductions: {
        Args: Record<PropertyKey, never>;
        Returns: {
          approved_at: string;
          categories: string[];
          founder_email: string;
          founder_first_name: string;
          founder_last_name: string;
          match_id: string;
          startup_description: string;
          startup_name: string;
        }[];
      };
      my_matches: {
        Args: Record<PropertyKey, never>;
        Returns: {
          business_name: string;
          categories: string[];
          consultation_details: string;
          created_at: string;
          decided_at: string;
          link_url: string;
          match_id: string;
          offers_free_consultation: boolean;
          proof_points: string;
          provider_id: string;
          provider_listed: boolean;
          status: Database["portal"]["Enums"]["match_status"];
          website_url: string;
          what_we_do: string;
          who_we_serve: string;
        }[];
      };
      request_intro: { Args: { p_provider: string }; Returns: string };
      save_about_me: {
        Args: { p_linkedin_url: string; p_one_liner: string; p_startup_name: string };
        Returns: undefined;
      };
      save_provider_profile: {
        Args: {
          p_business_name: string;
          p_capacity_confirmed: boolean;
          p_categories: string[];
          p_consultation_details: string;
          p_first_name: string;
          p_last_name: string;
          p_level: Database["portal"]["Enums"]["provider_level"];
          p_link_url: string;
          p_offers_free_consultation: boolean;
          p_proof_points: string;
          p_what_we_do: string;
          p_who_we_serve: string;
        };
        Returns: string;
      };
      set_my_payment_email: { Args: { p_email: string }; Returns: undefined };
    };
    Enums: {
      entitlement_source: "airtable" | "bevy" | "manual" | "stripe";
      match_status: "pending" | "approved" | "declined";
      org_kind: "startup" | "investment_firm" | "service_business";
      provider_level: "directory" | "matching";
      role:
        | "applicant"
        | "competing_founder"
        | "guest"
        | "attendee"
        | "provider"
        | "judge"
        | "investor"
        | "admin";
    };
    CompositeTypes: {
      [_ in never]: never;
    };
  };
};

type DatabaseWithoutInternals = Omit<Database, "__InternalSupabase">;

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "portal">];

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals;
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R;
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    ? (DefaultSchema["Tables"] & DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
        Row: infer R;
      }
      ? R
      : never
    : never;

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    keyof DefaultSchema["Tables"] | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals;
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I;
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Insert: infer I;
      }
      ? I
      : never
    : never;

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    keyof DefaultSchema["Tables"] | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals;
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U;
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Update: infer U;
      }
      ? U
      : never
    : never;

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    keyof DefaultSchema["Enums"] | { schema: keyof DatabaseWithoutInternals },
  EnumName extends (DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals;
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never) = never,
> = DefaultSchemaEnumNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
    ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
    : never;

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    keyof DefaultSchema["CompositeTypes"] | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends (PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals;
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never) = never,
> = PublicCompositeTypeNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
    ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
    : never;

export const Constants = {
  portal: {
    Enums: {
      entitlement_source: ["airtable", "bevy", "manual", "stripe"],
      match_status: ["pending", "approved", "declined"],
      org_kind: ["startup", "investment_firm", "service_business"],
      provider_level: ["directory", "matching"],
      role: [
        "applicant",
        "competing_founder",
        "guest",
        "attendee",
        "provider",
        "judge",
        "investor",
        "admin",
      ],
    },
  },
} as const;
