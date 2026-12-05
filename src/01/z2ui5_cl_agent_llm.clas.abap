"! The language model of the agent addon - the factory every AI feature
"! asks (generative UI, the in-app copilot) and the wrapper around the
"! configured provider:
"!
"!   DATA(llm) = z2ui5_cl_agent_llm=&gt;create( ).
"!   DATA(answer) = llm-&gt;chat( VALUE #( purpose = `genui` app = `ZCL_MY_APP`
"!                                       system = `...` schema = `{...}`
"!                                       t_message = VALUE #( ( role = `user` content = `...` ) ) ) ).
"!
"! create( ) reads the agent settings (z2ui5_cl_agent_settings, kind LLM):
"! the provider class (default z2ui5_cl_agent_llm_claude, or a class of
"! your own implementing z2ui5_if_agent_llm - SAP AI Core, Bedrock, a
"! gateway), and wraps it. The wrapper fills in the effort and max_tokens
"! of the settings, refuses an answer that stopped for refusal, max_tokens
"! or a full context window (z2ui5_cx_agent_llm - never parsed), parses a
"! structured answer into json, and writes one audit entry per call into
"! Z2UI5_T_14 (operation llm): who, which app, purpose, model, tokens,
"! duration, outcome - the prompt and the answer only when the setting
"! log_prompts is on.
"!
"! Unit tests replace the provider with set_double( ) (a
"! z2ui5_cl_agent_llm_double with canned answers) and the transport of the
"! shipped providers with set_http( ) - no test reaches a real model.
CLASS z2ui5_cl_agent_llm DEFINITION PUBLIC FINAL CREATE PRIVATE.

  PUBLIC SECTION.

    INTERFACES z2ui5_if_agent_llm.
    ALIASES chat FOR z2ui5_if_agent_llm~chat.

    CONSTANTS c_default_max_tokens TYPE i VALUE 16000.
    "! What of one prompt or answer the audit keeps when it keeps them.
    CONSTANTS c_audit_text TYPE i VALUE 400.

    "! The configured language model, wrapped (see the class comment).
    "! Raises z2ui5_cx_agent_llm (config) when the provider class is not
    "! usable or - for the default provider - neither a key nor a
    "! destination is set.
    CLASS-METHODS create
      RETURNING
        VALUE(result) TYPE REF TO z2ui5_cl_agent_llm
      RAISING
        z2ui5_cx_agent_llm.

    "! Whether create( ) would succeed - for a UI that hides an AI feature
    "! that is not set up.
    CLASS-METHODS check_configured
      RETURNING
        VALUE(result) TYPE abap_bool.

    "! Test seam: every create( ) wraps this instance instead of the
    "! configured provider, until reset with an unbound reference.
    CLASS-METHODS set_double
      IMPORTING
        llm TYPE REF TO z2ui5_if_agent_llm OPTIONAL.

    "! Test seam: the transport the shipped provider sends with.
    CLASS-METHODS set_http
      IMPORTING
        http TYPE REF TO z2ui5_if_agent_llm_http OPTIONAL.

    "! The transport of this platform: the test seam, else
    "! z2ui5_cl_agent_llm_std (ABAP Standard, package 03) or
    "! z2ui5_cl_agent_llm_cloud (ABAP Cloud, package 04) - whichever is
    "! installed.
    CLASS-METHODS get_http
      RETURNING
        VALUE(result) TYPE REF TO z2ui5_if_agent_llm_http
      RAISING
        z2ui5_cx_agent_llm.

    "! The provider class name in effect.
    CLASS-METHODS get_provider
      RETURNING
        VALUE(result) TYPE string.

    "! The provider class when the settings name none: z2ui5_cl_agent_llm_claude,
    "! read from a typed reference - a namespace rename rewrites it, a literal
    "! it would not.
    CLASS-METHODS get_default_provider
      RETURNING
        VALUE(result) TYPE string.

  PROTECTED SECTION.

  PRIVATE SECTION.

    CLASS-DATA gi_double TYPE REF TO z2ui5_if_agent_llm.
    CLASS-DATA gi_http TYPE REF TO z2ui5_if_agent_llm_http.

    DATA mi_inner TYPE REF TO z2ui5_if_agent_llm.
    DATA mv_provider TYPE string.

    METHODS audit
      IMPORTING
        is_request  TYPE z2ui5_if_agent_llm=>ty_s_request
        is_response TYPE z2ui5_if_agent_llm=>ty_s_response
        ms          TYPE i
        error       TYPE string OPTIONAL.

ENDCLASS.


CLASS z2ui5_cl_agent_llm IMPLEMENTATION.

  METHOD set_double.

    gi_double = llm.

  ENDMETHOD.

  METHOD set_http.

    gi_http = http.

  ENDMETHOD.

  METHOD get_provider.

    IF gi_double IS BOUND.
      result = z2ui5_cl_ui5_util_context=>rtti_get_classname_by_ref( gi_double ).
      RETURN.
    ENDIF.
    result = to_upper( condense( z2ui5_cl_agent_settings=>get_llm( z2ui5_cl_agent_settings=>cs_llm-provider ) ) ).
    IF result IS INITIAL.
      result = get_default_provider( ).
    ENDIF.

  ENDMETHOD.

  METHOD check_configured.

    TRY.
        create( ).
        result = abap_true.
      CATCH z2ui5_cx_agent_llm.
        result = abap_false.
    ENDTRY.

  ENDMETHOD.

  METHOD create.

    DATA li_inner TYPE REF TO z2ui5_if_agent_llm.
    " stays unbound - only its type is read (rtti_get_ref_type_name)
    DATA li_llm TYPE REF TO z2ui5_if_agent_llm.
    DATA lv_intf TYPE string.
        DATA lx TYPE REF TO cx_root.

    CREATE OBJECT result.
    result->mv_provider = get_provider( ).
    IF gi_double IS BOUND.
      result->mi_inner = gi_double.
      RETURN.
    ENDIF.

    IF result->mv_provider = get_default_provider( )
        AND z2ui5_cl_agent_settings=>check_llm_key( ) = abap_false
        AND z2ui5_cl_agent_settings=>get_llm( z2ui5_cl_agent_settings=>cs_llm-destination ) IS INITIAL.
      RAISE EXCEPTION TYPE z2ui5_cx_agent_llm
        EXPORTING
          kind = z2ui5_cx_agent_llm=>cs_kind-config
          text = |no language model is configured - an agent administrator sets an API key or a destination | &&
                 |in the agent settings ({ z2ui5_cl_agent_settings=>get_admin_app( ) }, "Language model")|.
    ENDIF.
    lv_intf = z2ui5_cl_ui5_util_context=>rtti_get_ref_type_name( li_llm ).
    IF z2ui5_cl_ui5_util_context=>rtti_check_class_impl_intf( class = result->mv_provider
                                                              intf  = lv_intf ) = abap_false.
      RAISE EXCEPTION TYPE z2ui5_cx_agent_llm
        EXPORTING
          kind = z2ui5_cx_agent_llm=>cs_kind-config
          text = |the language model provider { result->mv_provider } is no class implementing { lv_intf }|.
    ENDIF.
    TRY.
        CREATE OBJECT li_inner TYPE (result->mv_provider).
        result->mi_inner = li_inner.
      CATCH cx_root INTO lx.
        RAISE EXCEPTION TYPE z2ui5_cx_agent_llm
          EXPORTING
            kind     = z2ui5_cx_agent_llm=>cs_kind-config
            text     = |the language model provider { result->mv_provider } cannot be created - { lx->get_text( ) }|
            previous = lx.
    ENDTRY.

  ENDMETHOD.

  METHOD get_http.

    DATA li_http TYPE REF TO z2ui5_if_agent_llm_http.
    DATA lt_class TYPE string_table.
    DATA lo_self TYPE REF TO z2ui5_cl_agent_llm.
    DATA lv_prefix TYPE string.
    DATA temp12 TYPE string_table.
    DATA temp4 LIKE LINE OF temp12.
    DATA temp5 LIKE LINE OF temp12.
    DATA lv_intf TYPE string.
    DATA lv_class LIKE LINE OF lt_class.
    DATA temp14 TYPE string.
    DATA temp15 TYPE string.
    DATA temp6 TYPE string.
    DATA temp7 TYPE string.

    IF gi_http IS BOUND.
      result = gi_http.
      RETURN.
    ENDIF.
    " the two entries ship on different branches (standard / cloud), so they
    " are named, not referenced - behind the prefix of this class's own name,
    " which a namespace rename carries along
    lv_prefix = substring_before( val = z2ui5_cl_ui5_util_context=>rtti_get_ref_type_name( lo_self )
                                        sub = `CL_AGENT_LLM` ).
    CLEAR temp12.
    temp4 = lv_prefix && `CL_AGENT_LLM_STD`.
    INSERT temp4 INTO TABLE temp12.
    temp5 = lv_prefix && `CL_AGENT_LLM_CLOUD`.
    INSERT temp5 INTO TABLE temp12.
    lt_class = temp12.
    lv_intf = z2ui5_cl_ui5_util_context=>rtti_get_ref_type_name( li_http ).
    LOOP AT lt_class INTO lv_class.
      IF z2ui5_cl_ui5_util_context=>rtti_check_class_impl_intf( class = lv_class
                                                                intf  = lv_intf ) = abap_false.
        CONTINUE.
      ENDIF.
      TRY.
          CREATE OBJECT li_http TYPE (lv_class).
          result = li_http.
          RETURN.
        CATCH cx_root ##NO_HANDLER.
          " the other platform's class - try the next
      ENDTRY.
    ENDLOOP.
    CLEAR temp14.
    READ TABLE lt_class INTO temp15 INDEX 1.
    IF sy-subrc = 0.
      temp14 = temp15.
    ENDIF.
    CLEAR temp6.
    READ TABLE lt_class INTO temp7 INDEX 2.
    IF sy-subrc = 0.
      temp6 = temp7.
    ENDIF.
    RAISE EXCEPTION TYPE z2ui5_cx_agent_llm
      EXPORTING
        kind = z2ui5_cx_agent_llm=>cs_kind-config
        text = |no HTTP transport for the language model - install the branch of your platform | &&
               |(standard: { temp14 }, cloud: { temp6 })|.

  ENDMETHOD.

  METHOD z2ui5_if_agent_llm~chat.

    DATA lx TYPE REF TO z2ui5_cx_agent_llm.

    DATA ls_request LIKE is_request.
    DATA lv_start TYPE timestampl.
              DATA lx_parse TYPE REF TO cx_root.
        DATA lx_provider TYPE REF TO cx_root.
    ls_request = is_request.
    IF ls_request-effort IS INITIAL.
      ls_request-effort = to_lower( z2ui5_cl_agent_settings=>get_llm( z2ui5_cl_agent_settings=>cs_llm-effort ) ).
    ENDIF.
    IF ls_request-effort IS INITIAL.
      ls_request-effort = z2ui5_if_agent_llm=>cs_effort-low.
    ENDIF.
    IF ls_request-max_tokens <= 0.
      TRY.
          ls_request-max_tokens = z2ui5_cl_agent_settings=>get_llm( z2ui5_cl_agent_settings=>cs_llm-max_tokens ).
        CATCH cx_root.
          CLEAR ls_request-max_tokens.
      ENDTRY.
    ENDIF.
    IF ls_request-max_tokens <= 0.
      ls_request-max_tokens = c_default_max_tokens.
    ENDIF.

    lv_start = z2ui5_cl_ui5_util_context=>time_get_timestampl( ).
    TRY.
        result = mi_inner->chat( ls_request ).

        " the stop reason first - a declined or cut-off answer is never parsed
        IF result-stop_reason = z2ui5_if_agent_llm=>cs_stop-refusal.
          RAISE EXCEPTION TYPE z2ui5_cx_agent_llm
            EXPORTING
              kind = z2ui5_cx_agent_llm=>cs_kind-refusal
              text = `the language model declined to answer this request (stop reason refusal)`.
        ENDIF.
        IF result-stop_reason = z2ui5_if_agent_llm=>cs_stop-max_tokens.
          RAISE EXCEPTION TYPE z2ui5_cx_agent_llm
            EXPORTING
              kind = z2ui5_cx_agent_llm=>cs_kind-max_tokens
              text = |the answer of the language model was cut off at { ls_request-max_tokens } tokens (stop reason max_tokens)|.
        ENDIF.
        IF result-stop_reason = z2ui5_if_agent_llm=>cs_stop-context_window.
          RAISE EXCEPTION TYPE z2ui5_cx_agent_llm
            EXPORTING
              kind = z2ui5_cx_agent_llm=>cs_kind-max_tokens
              text = |the answer of the language model was cut off - the context window is full (stop reason { result-stop_reason })|.
        ENDIF.
        " only end_turn and stop_sequence are an answer (z2ui5_if_agent_llm):
        " a pause_turn, a tool_use or a provider's own reason (a guardrail
        " that intervened, a content filter) passed as one, and its text was
        " shown as the answer
        IF result-stop_reason IS NOT INITIAL
            AND result-stop_reason <> z2ui5_if_agent_llm=>cs_stop-end_turn
            AND result-stop_reason <> z2ui5_if_agent_llm=>cs_stop-stop_sequence.
          RAISE EXCEPTION TYPE z2ui5_cx_agent_llm
            EXPORTING
              kind = z2ui5_cx_agent_llm=>cs_kind-response
              text = |the language model stopped without an answer (stop reason { result-stop_reason })|.
        ENDIF.
        IF ls_request-schema IS NOT INITIAL AND result-json IS NOT BOUND.
          TRY.
              result-json = z2ui5_cl_agent_ajs=>parse( iv_json            = result-text
                                                   iv_keep_item_order = abap_true ).
            CATCH cx_root INTO lx_parse.
              RAISE EXCEPTION TYPE z2ui5_cx_agent_llm
                EXPORTING
                  kind     = z2ui5_cx_agent_llm=>cs_kind-response
                  text     = `the language model did not answer with the requested JSON`
                  previous = lx_parse.
          ENDTRY.
        ENDIF.
        audit( is_request  = ls_request
               is_response = result
               ms          = z2ui5_cl_ui5_util_context=>time_diff_milliseconds(
                                 time_from = lv_start
                                 time_to   = z2ui5_cl_ui5_util_context=>time_get_timestampl( ) ) ).

      CATCH z2ui5_cx_agent_llm INTO lx.
        audit( is_request  = ls_request
               is_response = result
               ms          = z2ui5_cl_ui5_util_context=>time_diff_milliseconds(
                                 time_from = lv_start
                                 time_to   = z2ui5_cl_ui5_util_context=>time_get_timestampl( ) )
               error       = |{ lx->kind }: { lx->get_text( ) }| ).
        RAISE EXCEPTION lx.
      CATCH cx_root INTO lx_provider.
        " a provider of your own may fail with anything (a conversion,
        " CX_SY_NO_HANDLER): audited and raised as the one exception the
        " callers handle - generate( ) of generative UI promises never to raise
        CREATE OBJECT lx EXPORTING kind = z2ui5_cx_agent_llm=>cs_kind-response text = |the language model provider { mv_provider } failed - { lx_provider->get_text( ) }| previous = lx_provider.
        audit( is_request  = ls_request
               is_response = result
               ms          = z2ui5_cl_ui5_util_context=>time_diff_milliseconds(
                                 time_from = lv_start
                                 time_to   = z2ui5_cl_ui5_util_context=>time_get_timestampl( ) )
               error       = |{ lx->kind }: { lx->get_text( ) }| ).
        RAISE EXCEPTION lx.
    ENDTRY.

  ENDMETHOD.

  METHOD audit.

    DATA lt_message TYPE string_table.

    DATA temp16 TYPE string.
    DATA lv_args TYPE string.
      DATA lv_room TYPE i.
      DATA lv_omitted TYPE i.
      DATA lv_index TYPE i.
        DATA ls_message TYPE z2ui5_if_agent_llm=>ty_s_message.
        DATA lv_message TYPE string.
      DATA temp17 TYPE string.
    DATA temp18 TYPE z2ui5_cl_agent_audit=>ty_s_entry.
    DATA temp8 TYPE z2ui5_cl_agent_audit=>ty_s_entry-outcome.
    IF is_request-schema IS NOT INITIAL.
      temp16 = `true`.
    ELSE.
      temp16 = `false`.
    ENDIF.
    lv_args = |\{"model":{ z2ui5_cl_agent_viewxml=>json_string( is_response-model ) }| &&
                    |,"effort":{ z2ui5_cl_agent_viewxml=>json_string( is_request-effort ) }| &&
                    |,"structured":{ temp16 }| &&
                    |,"stop_reason":{ z2ui5_cl_agent_viewxml=>json_string( is_response-stop_reason ) }| &&
                    |,"input_tokens":{ is_response-usage-input_tokens }| &&
                    |,"output_tokens":{ is_response-usage-output_tokens }| &&
                    |,"cache_read":{ is_response-usage-cache_read }| &&
                    |,"cache_write":{ is_response-usage-cache_write }| &&
                    |,"ms":{ ms }|.
    " privacy: what the user and the screen said only when asked to keep it.
    " The answer first and every text cut before it is escaped: the audit
    " keeps 2000 characters, and the last message (a copilot question carries
    " the whole screen) filled them - the answer was never kept, and the
    " args were no JSON any more. Of the messages, each cut as well, as many
    " as fit are kept - the last ones, the question of this call - and the
    " rest counted: a long conversation of cut messages overran the 2000
    " characters all the same.
    IF z2ui5_cl_agent_settings=>check_llm( z2ui5_cl_agent_settings=>cs_llm-log_prompts ) = abap_true.
      lv_args = |{ lv_args },"answer":{ z2ui5_cl_agent_viewxml=>json_string( z2ui5_cl_agent_viewxml=>cut( val = is_response-text
                                                                                                         len = c_audit_text ) ) }|.
      " room for ,"messages":[...],"messages_omitted":<n>} after the answer
      lv_room = z2ui5_cl_agent_audit=>c_max_args - strlen( lv_args ) - 50.
      lv_omitted = 0.
      lv_index = lines( is_request-t_message ).
      WHILE lv_index > 0.
        READ TABLE is_request-t_message INTO ls_message INDEX lv_index.
        lv_message = |\{"role":{ z2ui5_cl_agent_viewxml=>json_string( ls_message-role ) }| &&
                           |,"content":{ z2ui5_cl_agent_viewxml=>json_string( z2ui5_cl_agent_viewxml=>cut( val = ls_message-content
                                                                                                            len = c_audit_text ) ) }\}|.
        IF lv_omitted = 0 AND strlen( lv_message ) + 1 <= lv_room.
          INSERT lv_message INTO lt_message INDEX 1.
          lv_room = lv_room - strlen( lv_message ) - 1.
        ELSE.
          lv_omitted = lv_omitted + 1.
        ENDIF.
        lv_index = lv_index - 1.
      ENDWHILE.
      IF lv_omitted > 0.
        temp17 = |,"messages_omitted":{ lv_omitted }|.
      ELSE.
        CLEAR temp17.
      ENDIF.
      lv_args = |{ lv_args },"messages":[{ concat_lines_of( table = lt_message
                                                            sep   = `,` ) }]| &&
                |{ temp17 }|.
    ENDIF.

    CLEAR temp18.
    temp18-app = is_request-app.
    temp18-operation = `llm`.
    temp18-event = is_request-purpose.
    temp18-args = |{ lv_args }\}|.
    IF error IS INITIAL.
      temp8 = z2ui5_cl_agent_audit=>cs_outcome-ok.
    ELSE.
      temp8 = z2ui5_cl_agent_audit=>cs_outcome-error.
    ENDIF.
    temp18-outcome = temp8.
    temp18-text = error.
    temp18-client = mv_provider.
    z2ui5_cl_agent_audit=>log( temp18 ).

  ENDMETHOD.

  METHOD get_default_provider.

    DATA lo_default TYPE REF TO z2ui5_cl_agent_llm_claude.
    result = z2ui5_cl_ui5_util_context=>rtti_get_ref_type_name( lo_default ).

  ENDMETHOD.

ENDCLASS.
