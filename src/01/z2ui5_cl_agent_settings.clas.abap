"! The agent endpoint's settings and policy - table Z2UI5_T_17.
"!
"! One row per setting, keyed by KIND / APP / ITEM:
"!   ENABLED    APP *            VALUE X       the endpoint answers tool calls
"!                                            at all (default: no row = OFF)
"!   APP        APP pattern      VALUE allow   start apps that do not implement
"!                                            z2ui5_if_agent_app
"!                               VALUE deny    never start them, even when
"!                                            they implement it
"!   EVENT      APP pattern      ITEM event    VALUE allowed / confirm /
"!                                            forbidden - next to what the app
"!                                            says itself; the stricter wins
"!   SENSITIVE  APP pattern      ITEM field    the audit log masks the value
"!   ADMIN      APP user name                 may change these settings
"!   URL        APP *            VALUE url     the abap2UI5 page a handover
"!                                            sends the user to
"!   LLM        APP *            ITEM name     the language model and the AI
"!                                            features (cs_llm) - get_llm( ),
"!                                            set_llm( ); the API key is never
"!                                            read back by an app, only whether
"!                                            it is set (check_llm_key)
"! Patterns are CP patterns (*, +), compared upper case.
"!
"! The addon's own apps (z2ui5_cl_agent_app_*) are never agent-operable,
"! whatever the settings say: an agent must not change its own rules.
CLASS z2ui5_cl_agent_settings DEFINITION PUBLIC FINAL CREATE PUBLIC.

  PUBLIC SECTION.

    CONSTANTS:
      BEGIN OF cs_kind,
        enabled   TYPE string VALUE `ENABLED`,
        app       TYPE string VALUE `APP`,
        event     TYPE string VALUE `EVENT`,
        sensitive TYPE string VALUE `SENSITIVE`,
        admin     TYPE string VALUE `ADMIN`,
        url       TYPE string VALUE `URL`,
        llm       TYPE string VALUE `LLM`,
      END OF cs_kind.

    CONSTANTS:
      "! The items of kind LLM. provider: the class implementing
      "! z2ui5_if_agent_llm (default z2ui5_cl_agent_llm_claude); model,
      "! effort, max_tokens, timeout (seconds): of every call; url,
      "! destination, key: where the provider sends it (z2ui5_if_agent_llm_http);
      "! fallback (on/off, default on): the server-side refusal fallback of
      "! the Claude API, beta its header value; log_prompts (on/off, default
      "! off): the audit log keeps the prompt and the answer; genui_samples
      "! (on/off, default off): generative UI shows the model a few rows;
      "! genui_repair (on/off, default on): one repair round with the
      "! validation errors; copilot (on/off, default off): the in-app
      "! copilot answers; copilot_act (on/off, default off): it may propose
      "! actions.
      BEGIN OF cs_llm,
        provider      TYPE string VALUE `PROVIDER`,
        model         TYPE string VALUE `MODEL`,
        effort        TYPE string VALUE `EFFORT`,
        max_tokens    TYPE string VALUE `MAX_TOKENS`,
        timeout       TYPE string VALUE `TIMEOUT`,
        url           TYPE string VALUE `URL`,
        destination   TYPE string VALUE `DESTINATION`,
        key           TYPE string VALUE `KEY`,
        fallback      TYPE string VALUE `FALLBACK`,
        beta          TYPE string VALUE `BETA`,
        log_prompts   TYPE string VALUE `LOG_PROMPTS`,
        genui_samples TYPE string VALUE `GENUI_SAMPLES`,
        genui_repair  TYPE string VALUE `GENUI_REPAIR`,
        copilot       TYPE string VALUE `COPILOT`,
        copilot_act   TYPE string VALUE `COPILOT_ACT`,
      END OF cs_llm.

    CONSTANTS:
      BEGIN OF cs_app_rule,
        allow TYPE string VALUE `allow`,
        deny  TYPE string VALUE `deny`,
      END OF cs_app_rule.

    "! Where a handover sends the user when no URL is set: the ICF node the
    "! abap2UI5 documentation installs.
    CONSTANTS c_default_url TYPE string VALUE `/sap/bc/z2ui5`.

    "! The event that opens the in-app copilot (z2ui5_cl_agent_copilot) -
    "! forbidden for agents on every screen: the copilot is for people.
    CONSTANTS c_copilot_event TYPE string VALUE `Z2UI5_AGENT_COPILOT`.

    TYPES ty_t_setting TYPE STANDARD TABLE OF z2ui5_t_17 WITH DEFAULT KEY.

    TYPES:
      "! An app an agent may start. source: interface (it implements
      "! z2ui5_if_agent_app) or setting (an administrator allowed it).
      BEGIN OF ty_s_app,
        app         TYPE string,
        description TYPE string,
        source      TYPE string,
      END OF ty_s_app.
    TYPES ty_t_app TYPE STANDARD TABLE OF ty_s_app WITH DEFAULT KEY.

    TYPES:
      "! The verdict on one event: policy (z2ui5_if_agent_app=&gt;cs_policy)
      "! and who decided it, in words.
      BEGIN OF ty_s_policy,
        policy TYPE string,
        source TYPE string,
      END OF ty_s_policy.

    CLASS-METHODS check_enabled
      RETURNING
        VALUE(result) TYPE abap_bool.

    CLASS-METHODS set_enabled
      IMPORTING
        val TYPE abap_bool.

    "! Whether the user may change the settings. Nobody may until the first
    "! administrator is added - by admin_add( ) run in the system (README,
    "! "Installation").
    CLASS-METHODS check_admin
      IMPORTING
        uname         TYPE clike OPTIONAL
      RETURNING
        VALUE(result) TYPE abap_bool.

    CLASS-METHODS check_admin_defined
      RETURNING
        VALUE(result) TYPE abap_bool.

    CLASS-METHODS admin_add
      IMPORTING
        uname TYPE clike.

    "! Every setting - the value of the API key masked.
    CLASS-METHODS get_all
      RETURNING
        VALUE(result) TYPE ty_t_setting.

    CLASS-METHODS save
      IMPORTING
        kind  TYPE clike
        app   TYPE clike
        item  TYPE clike OPTIONAL
        value TYPE clike OPTIONAL.

    "! Why a setting does not fit the table (app and item 60, value 255
    "! characters) - empty when it fits. save( ) would cut it, and a pattern
    "! or a key cut short is another one.
    CLASS-METHODS check_fits
      IMPORTING
        app           TYPE clike OPTIONAL
        item          TYPE clike OPTIONAL
        value         TYPE clike OPTIONAL
      RETURNING
        VALUE(result) TYPE string.

    CLASS-METHODS remove
      IMPORTING
        kind TYPE clike
        app  TYPE clike
        item TYPE clike OPTIONAL.

    "! Forget the buffered settings (they are read once per request).
    CLASS-METHODS refresh.

    "! Test seam: this roll area runs on these settings instead of table
    "! Z2UI5_T_17 - save( ), remove( ), set_enabled( ), set_llm( ) and
    "! admin_add( ) change only them, refresh( ) keeps them, and the table
    "! is neither read nor written nor committed until end_test_buffer( ).
    "! Unit tests use it: they must never change, or commit, the settings of
    "! the system they run in.
    CLASS-METHODS set_test_buffer
      IMPORTING
        settings TYPE ty_t_setting OPTIONAL.

    "! Back to table Z2UI5_T_17 after set_test_buffer( ).
    CLASS-METHODS end_test_buffer.

    "! Whether an agent may start the class, and if not, why not.
    CLASS-METHODS check_app
      IMPORTING
        app           TYPE clike
      EXPORTING
        reason        TYPE string
        VALUE(result) TYPE abap_bool.

    "! The apps an agent may start, sorted, optionally filtered by a
    "! case-insensitive substring of the class name.
    CLASS-METHODS get_apps
      IMPORTING
        filter        TYPE clike OPTIONAL
      RETURNING
        VALUE(result) TYPE ty_t_app.

    "! What the app class says about itself (empty when it does not
    "! implement z2ui5_if_agent_app or its describe( ) fails).
    CLASS-METHODS get_app_info
      IMPORTING
        app           TYPE clike
      RETURNING
        VALUE(result) TYPE z2ui5_if_agent_app=>ty_s_info.

    "! The policy of an event on the screen of app, in a session started
    "! with app_start: the stricter of the app's own rules (describe( ))
    "! and the EVENT settings matching either class; every event of the
    "! addon's own apps, and of an app an agent may not start
    "! (check_app( )), is forbidden.
    CLASS-METHODS get_policy
      IMPORTING
        app_start     TYPE clike
        app           TYPE clike
        event         TYPE clike
      RETURNING
        VALUE(result) TYPE ty_s_policy.

    "! Whether a value at this model path / under this name is masked in
    "! the audit log.
    CLASS-METHODS check_sensitive
      IMPORTING
        app           TYPE clike
        path          TYPE clike
        name          TYPE clike OPTIONAL
      RETURNING
        VALUE(result) TYPE abap_bool.

    "! The abap2UI5 URL that restores a draft in the browser.
    CLASS-METHODS get_handover_url
      IMPORTING
        app           TYPE clike
        draft         TYPE clike
      RETURNING
        VALUE(result) TYPE string.

    "! A language model setting (cs_llm) - empty when not set. Never the
    "! key: get_llm_key( ) is for the provider only.
    CLASS-METHODS get_llm
      IMPORTING
        item          TYPE clike
      RETURNING
        VALUE(result) TYPE string.

    "! An on/off setting of kind LLM, with its default when not set.
    CLASS-METHODS check_llm
      IMPORTING
        item          TYPE clike
        default_value TYPE abap_bool DEFAULT abap_false
      RETURNING
        VALUE(result) TYPE abap_bool.

    "! Store a language model setting - an empty value removes it.
    CLASS-METHODS set_llm
      IMPORTING
        item  TYPE clike
        value TYPE clike OPTIONAL.

    "! Whether an API key is stored - what the settings app shows of it.
    CLASS-METHODS check_llm_key
      RETURNING
        VALUE(result) TYPE abap_bool.

    "! The stored API key - for a provider's outbound call only.
    CLASS-METHODS get_llm_key
      RETURNING
        VALUE(result) TYPE string.

    "! How long a session lives - the draft expiry of the abap2UI5
    "! configuration (z2ui5_if_ui5_exit, draft_exp_time_in_hours).
    CLASS-METHODS get_expiry_hours
      RETURNING
        VALUE(result) TYPE i.

    "! The interface names, read from typed references - a namespace rename
    "! rewrites a reference, never a literal - for checks and for texts
    "! that name them.
    CLASS-METHODS if_app_name
      RETURNING
        VALUE(result) TYPE string.
    CLASS-METHODS if_agent_app_name
      RETURNING
        VALUE(result) TYPE string.

    "! The settings app z2ui5_cl_agent_app_admin, for texts that send a user
    "! there - behind the prefix of this class's own name (package 02 is not
    "! referenced from here), which a namespace rename carries along.
    CLASS-METHODS get_admin_app
      RETURNING
        VALUE(result) TYPE string.

  PROTECTED SECTION.

  PRIVATE SECTION.

    "! The prefix of every object of this addon (Z2UI5_, or the name of a
    "! renamed installation), read from this class's own name.
    CLASS-METHODS prefix
      RETURNING
        VALUE(result) TYPE string.

    TYPES:
      BEGIN OF ty_s_info_buffer,
        app  TYPE string,
        info TYPE z2ui5_if_agent_app=>ty_s_info,
      END OF ty_s_info_buffer.
    TYPES ty_t_info_buffer TYPE STANDARD TABLE OF ty_s_info_buffer WITH DEFAULT KEY.

    CLASS-DATA gt_setting  TYPE ty_t_setting.
    CLASS-DATA gv_loaded   TYPE abap_bool.
    "! set_test_buffer( ) is active: gt_setting is the store
    CLASS-DATA gv_test     TYPE abap_bool.
    CLASS-DATA gt_info     TYPE ty_t_info_buffer.

    CLASS-METHODS load.

    CLASS-METHODS check_own_app
      IMPORTING
        app           TYPE string
      RETURNING
        VALUE(result) TYPE abap_bool.

    CLASS-METHODS strictest
      IMPORTING
        a             TYPE string
        b             TYPE string
      RETURNING
        VALUE(result) TYPE abap_bool.

ENDCLASS.


CLASS z2ui5_cl_agent_settings IMPLEMENTATION.

  METHOD load.

    IF gv_loaded = abap_true.
      RETURN.
    ENDIF.
    SELECT * FROM z2ui5_t_17 INTO TABLE gt_setting ORDER BY PRIMARY KEY.
    gv_loaded = abap_true.

  ENDMETHOD.

  METHOD refresh.

    CLEAR gt_info.
    " under the test seam the buffer is the store - nothing to read again
    IF gv_test = abap_true.
      RETURN.
    ENDIF.
    CLEAR gt_setting.
    gv_loaded = abap_false.

  ENDMETHOD.

  METHOD set_test_buffer.

    gt_setting = settings.
    SORT gt_setting BY kind app item.
    CLEAR gt_info.
    gv_loaded = abap_true.
    gv_test = abap_true.

  ENDMETHOD.

  METHOD end_test_buffer.

    gv_test = abap_false.
    refresh( ).

  ENDMETHOD.

  METHOD get_all.
    DATA temp10 LIKE LINE OF result.
    DATA lr_setting LIKE REF TO temp10.

    load( ).
    result = gt_setting.
    " the API key never leaves this class but through get_llm_key( )
    LOOP AT result REFERENCE INTO lr_setting WHERE kind = cs_kind-llm AND item = cs_llm-key. "#EC CI_SORTSEQ
      lr_setting->value = `***`.
    ENDLOOP.

  ENDMETHOD.

  METHOD check_enabled.
    DATA ls_setting TYPE z2ui5_t_17.
    DATA temp1 TYPE xsdboolean.

    load( ).
    READ TABLE gt_setting INTO ls_setting WITH KEY kind = cs_kind-enabled. "#EC CI_SORTSEQ
    temp1 = boolc( sy-subrc = 0 AND ls_setting-value = abap_true ).
    result = temp1.

  ENDMETHOD.

  METHOD set_enabled.

    DATA temp11 TYPE string.
    IF val = abap_true.
      temp11 = `X`.
    ELSE.
      CLEAR temp11.
    ENDIF.
    save( kind  = cs_kind-enabled
          app   = `*`
          value = temp11 ).

  ENDMETHOD.

  METHOD check_admin.

    DATA lv_uname TYPE string.

    DATA temp12 TYPE string.
    DATA temp13 LIKE sy-subrc.
    DATA temp2 TYPE xsdboolean.
    IF uname IS SUPPLIED.
      temp12 = uname.
    ELSE.
      temp12 = sy-uname.
    ENDIF.
    lv_uname = temp12.
    lv_uname = to_upper( lv_uname ).
    load( ).
    READ TABLE gt_setting WITH KEY kind = cs_kind-admin app = lv_uname TRANSPORTING NO FIELDS.
    temp13 = sy-subrc.
    temp2 = boolc( temp13 = 0 ).
    result = temp2. "#EC CI_SORTSEQ

  ENDMETHOD.

  METHOD check_admin_defined.
    DATA temp14 LIKE sy-subrc.
    DATA temp3 TYPE xsdboolean.

    load( ).
    READ TABLE gt_setting WITH KEY kind = cs_kind-admin TRANSPORTING NO FIELDS.
    temp14 = sy-subrc.
    temp3 = boolc( temp14 = 0 ).
    result = temp3. "#EC CI_SORTSEQ

  ENDMETHOD.

  METHOD admin_add.

    " the bootstrap, run once in the system (README, "Installation") -
    " committed here, as nothing else would commit it there
    save( kind  = cs_kind-admin
          app   = to_upper( uname )
          value = `X` ).
    IF gv_test = abap_false.
      COMMIT WORK.
    ENDIF.

  ENDMETHOD.

  METHOD save.

    DATA ls_row TYPE z2ui5_t_17.

    ls_row-kind = to_upper( kind ).
    ls_row-app = to_upper( app ).
    ls_row-item = to_upper( item ).
    ls_row-value = value.
    ls_row-changed_by = sy-uname.
    ls_row-changed_at = z2ui5_cl_ui5_util_context=>time_get_timestampl( ).
    IF gv_test = abap_true.
      DELETE gt_setting WHERE kind = ls_row-kind AND app = ls_row-app AND item = ls_row-item.
      INSERT ls_row INTO TABLE gt_setting.
      SORT gt_setting BY kind app item.
    ELSE.
      MODIFY z2ui5_t_17 FROM ls_row.
    ENDIF.
    refresh( ).

  ENDMETHOD.

  METHOD check_fits.

    DATA ls_row TYPE z2ui5_t_17.

    " the characters the columns hold
    DATA temp15 TYPE REF TO cl_abap_elemdescr.
    DATA lv_app LIKE temp15->output_length.
    DATA temp16 TYPE REF TO cl_abap_elemdescr.
    DATA lv_item LIKE temp16->output_length.
    DATA temp17 TYPE REF TO cl_abap_elemdescr.
    DATA lv_value LIKE temp17->output_length.
    temp15 ?= cl_abap_typedescr=>describe_by_data( ls_row-app ).
    lv_app = temp15->output_length.
    temp16 ?= cl_abap_typedescr=>describe_by_data( ls_row-item ).
    lv_item = temp16->output_length.
    temp17 ?= cl_abap_typedescr=>describe_by_data( ls_row-value ).
    lv_value = temp17->output_length.
    IF strlen( app ) > lv_app.
      result = |{ strlen( app ) } characters - an app pattern or user name holds at most { lv_app }|.
    ELSEIF strlen( item ) > lv_item.
      result = |{ strlen( item ) } characters - an event or field pattern holds at most { lv_item }|.
    ELSEIF strlen( value ) > lv_value.
      result = |{ strlen( value ) } characters - a value holds at most { lv_value }|.
    ENDIF.

  ENDMETHOD.

  METHOD remove.

    DATA lv_kind TYPE z2ui5_t_17-kind.
    DATA lv_app TYPE z2ui5_t_17-app.
    DATA lv_item TYPE z2ui5_t_17-item.

    lv_kind = to_upper( kind ).
    lv_app = to_upper( app ).
    lv_item = to_upper( item ).
    IF gv_test = abap_true.
      DELETE gt_setting WHERE kind = lv_kind AND app = lv_app AND item = lv_item.
    ELSE.
      DELETE FROM z2ui5_t_17 WHERE kind = lv_kind AND app = lv_app AND item = lv_item.
    ENDIF.
    refresh( ).

  ENDMETHOD.

  METHOD check_own_app.

    " the addon's own apps change and show the rules - never agent-operable;
    " nor the copilot, which operates apps itself. Named behind the prefix of
    " this class's own name, which a namespace rename carries along - a
    " literal Z2UI5_ pattern matched nothing in a renamed installation
    DATA lv_prefix TYPE string.
    DATA temp4 TYPE xsdboolean.
    lv_prefix = prefix( ).
    temp4 = boolc( app CP |{ lv_prefix }CL_AGENT_APP_*| OR app CP |{ lv_prefix }CL_AGENT_COPILOT*| ).
    result = temp4.

  ENDMETHOD.

  METHOD check_app.

    DATA lv_app TYPE string.
    DATA ls_rule LIKE LINE OF gt_setting.

    CLEAR result.
    lv_app = to_upper( condense( app ) ).
    CLEAR reason.
    IF lv_app IS INITIAL.
      reason = `no class name given`.
      RETURN.
    ENDIF.
    IF check_own_app( lv_app ) = abap_true.
      reason = |{ lv_app } belongs to the agent addon itself and is never operable by an agent|.
      RETURN.
    ENDIF.
    IF z2ui5_cl_ui5_util_context=>rtti_check_class_impl_intf( class = lv_app
                                                              intf  = if_app_name( ) ) = abap_false.
      reason = |{ lv_app } is no abap2UI5 app (no class of that name implements { if_app_name( ) })|.
      RETURN.
    ENDIF.

    load( ).
    LOOP AT gt_setting INTO ls_rule WHERE kind = cs_kind-app. "#EC CI_SORTSEQ
      IF lv_app CP ls_rule-app AND ls_rule-value = cs_app_rule-deny.
        reason = |{ lv_app } is denied for agents by the setting APP { ls_rule-app }|.
        RETURN.
      ENDIF.
    ENDLOOP.

    IF z2ui5_cl_ui5_util_context=>rtti_check_class_impl_intf( class = lv_app
                                                              intf  = if_agent_app_name( ) ) = abap_true.
      result = abap_true.
      RETURN.
    ENDIF.

    LOOP AT gt_setting INTO ls_rule WHERE kind = cs_kind-app. "#EC CI_SORTSEQ
      IF lv_app CP ls_rule-app AND ls_rule-value = cs_app_rule-allow.
        result = abap_true.
        RETURN.
      ENDIF.
    ENDLOOP.

    reason = |{ lv_app } is not enabled for agents - the app implements { if_agent_app_name( ) } to opt in, | &&
             |or an administrator allows it in the agent settings ({ get_admin_app( ) })|.

  ENDMETHOD.

  METHOD get_apps.

    DATA lt_name TYPE string_table.
    DATA lv_filter TYPE string.
        DATA lt_impl TYPE z2ui5_cl_ui5_util_context=>ty_t_classes.
    DATA ls_impl LIKE LINE OF lt_impl.
      DATA temp18 TYPE z2ui5_cl_agent_settings=>ty_s_app.
    DATA lv_patterns LIKE abap_false.
    DATA ls_rule LIKE LINE OF gt_setting.
        DATA temp19 LIKE LINE OF lt_name.
        DATA temp1 TYPE string.
    DATA lv_name LIKE LINE OF lt_name.
      DATA temp20 LIKE sy-subrc.
      DATA temp21 LIKE sy-tabix.
      DATA lv_allowed TYPE abap_bool.
        DATA temp22 TYPE z2ui5_cl_agent_settings=>ty_s_app.
    DATA temp23 LIKE LINE OF result.
    DATA lr_app LIKE REF TO temp23.
      DATA lv_tabix LIKE sy-tabix.
      DATA lv_drop TYPE abap_bool.
      DATA temp5 TYPE xsdboolean.
        DATA temp6 TYPE xsdboolean.

    load( ).
    " the class directory: SEOMETAREL on ABAP Standard, XCO on ABAP Cloud -
    " where it cannot be read, the list holds what the settings name
    TRY.
        lt_impl = z2ui5_cl_ui5_util_context=>rtti_get_classes_impl_intf( if_agent_app_name( ) ).
      CATCH cx_root.
        CLEAR lt_impl.
    ENDTRY.
    LOOP AT lt_impl INTO ls_impl.
      CLEAR temp18.
      temp18-app = to_upper( ls_impl-classname ).
      temp18-source = `interface`.
      INSERT temp18 INTO TABLE result.
    ENDLOOP.

    " what an administrator allowed: names as they are, patterns against
    " every abap2UI5 app of the system
    lv_patterns = abap_false.
    LOOP AT gt_setting INTO ls_rule WHERE kind = cs_kind-app AND value = cs_app_rule-allow. "#EC CI_SORTSEQ
      IF ls_rule-app CA `*+`.
        lv_patterns = abap_true.
      ELSE.
        temp19 = ls_rule-app.
        INSERT temp19 INTO TABLE lt_name.
      ENDIF.
    ENDLOOP.
    IF lv_patterns = abap_true.
      TRY.
          lt_impl = z2ui5_cl_ui5_util_context=>rtti_get_classes_impl_intf( if_app_name( ) ).
        CATCH cx_root.
          CLEAR lt_impl.
      ENDTRY.
      LOOP AT lt_impl INTO ls_impl.
        temp1 = to_upper( ls_impl-classname ).
        INSERT temp1 INTO TABLE lt_name.
      ENDLOOP.
    ENDIF.
    LOOP AT lt_name INTO lv_name.
      temp21 = sy-tabix.
      READ TABLE result WITH KEY app = lv_name TRANSPORTING NO FIELDS.
      temp20 = sy-subrc.
      sy-tabix = temp21.
      IF temp20 = 0. "#EC CI_SORTSEQ
        CONTINUE.
      ENDIF.
      check_app( EXPORTING app    = lv_name
                 IMPORTING result = lv_allowed ).
      IF lv_allowed = abap_true.
        CLEAR temp22.
        temp22-app = lv_name.
        temp22-source = `setting`.
        INSERT temp22 INTO TABLE result.
      ENDIF.
    ENDLOOP.

    " the final word is check_app( ): denied and own apps go
    lv_filter = to_upper( condense( filter ) ).
    LOOP AT result REFERENCE INTO lr_app.
      lv_tabix = sy-tabix.
      temp5 = boolc( lv_filter IS NOT INITIAL AND find( val = lr_app->app sub = lv_filter ) < 0 ).
      lv_drop = temp5.
      IF lv_drop = abap_false AND lr_app->source = `interface`.
        check_app( EXPORTING app    = lr_app->app
                   IMPORTING result = lv_allowed ).
        temp6 = boolc( lv_allowed = abap_false ).
        lv_drop = temp6.
      ENDIF.
      IF lv_drop = abap_true.
        DELETE result INDEX lv_tabix.
        CONTINUE.
      ENDIF.
      lr_app->description = get_app_info( lr_app->app )-description.
    ENDLOOP.
    SORT result BY app.
    DELETE ADJACENT DUPLICATES FROM result COMPARING app.

  ENDMETHOD.

  METHOD get_app_info.

    DATA lo_app TYPE REF TO object.
    DATA lv_app TYPE string.
    DATA ls_buffer TYPE z2ui5_cl_agent_settings=>ty_s_info_buffer.
          DATA temp24 TYPE REF TO z2ui5_if_agent_app.
    DATA temp25 TYPE z2ui5_cl_agent_settings=>ty_s_info_buffer.

    lv_app = to_upper( condense( app ) ).
    READ TABLE gt_info INTO ls_buffer WITH KEY app = lv_app. "#EC CI_SORTSEQ
    IF sy-subrc = 0.
      result = ls_buffer-info.
      RETURN.
    ENDIF.

    IF z2ui5_cl_ui5_util_context=>rtti_check_class_impl_intf( class = lv_app
                                                              intf  = if_agent_app_name( ) ) = abap_true.
      TRY.
          CREATE OBJECT lo_app TYPE (lv_app).
          temp24 ?= lo_app.
          result = temp24->describe( ).
        CATCH cx_root.
          CLEAR result.
      ENDTRY.
    ENDIF.
    CLEAR temp25.
    temp25-app = lv_app.
    temp25-info = result.
    INSERT temp25 INTO TABLE gt_info.

  ENDMETHOD.

  METHOD strictest.

    " abap_true when b is stricter than a: forbidden > confirm > allowed
    DATA temp26 TYPE i.
    DATA lv_a LIKE temp26.
    DATA temp27 TYPE i.
    DATA lv_b LIKE temp27.
    DATA temp7 TYPE xsdboolean.
    IF a = z2ui5_if_agent_app=>cs_policy-forbidden.
      temp26 = 2.
    ELSEIF a = z2ui5_if_agent_app=>cs_policy-confirm.
      temp26 = 1.
    ELSE.
      temp26 = 0.
    ENDIF.
    lv_a = temp26.
    IF b = z2ui5_if_agent_app=>cs_policy-forbidden.
      temp27 = 2.
    ELSEIF b = z2ui5_if_agent_app=>cs_policy-confirm.
      temp27 = 1.
    ELSE.
      temp27 = 0.
    ENDIF.
    lv_b = temp27.
    temp7 = boolc( lv_b > lv_a ).
    result = temp7.

  ENDMETHOD.

  METHOD get_policy.

    DATA lv_app TYPE string.
    DATA lv_start TYPE string.
    DATA lv_event TYPE string.
    DATA lv_policy TYPE string.
    DATA lv_reason TYPE string.
    DATA lv_allowed TYPE abap_bool.
    DATA ls_info TYPE z2ui5_if_agent_app=>ty_s_info.
    DATA lv_matched LIKE abap_false.
    DATA ls_rule LIKE LINE OF ls_info-t_event.
    DATA ls_setting LIKE LINE OF gt_setting.

    lv_app = to_upper( condense( app ) ).
    lv_start = to_upper( condense( app_start ) ).
    lv_event = event.
    CLEAR result.
    result-policy = z2ui5_if_agent_app=>cs_policy-allowed.
    result-source = `default`.
    IF lv_event = c_copilot_event.
      CLEAR result.
      result-policy = z2ui5_if_agent_app=>cs_policy-forbidden.
      result-source = `the in-app copilot is for people - an agent never opens it`.
      RETURN.
    ENDIF.
    " the addon's own apps also when an operable app navigated there: an
    " agent must not change its own rules
    IF check_own_app( lv_app ) = abap_true.
      CLEAR result.
      result-policy = z2ui5_if_agent_app=>cs_policy-forbidden.
      result-source = |{ lv_app } belongs to the agent addon itself and is never operable by an agent|.
      RETURN.
    ENDIF.
    " an app an agent may not start is not operable either - reached by
    " navigation from an operable app (nav_app_call), or its opt-in (the
    " interface, an allow rule) gone or a deny rule added after the session
    " started: check_app( ) at app_start and app_attach alone left every
    " event of such an app allowed
    lv_reason = ``.
    check_app( EXPORTING app    = lv_app
               IMPORTING reason = lv_reason
                         result = lv_allowed ).
    IF lv_allowed = abap_false.
      CLEAR result.
      result-policy = z2ui5_if_agent_app=>cs_policy-forbidden.
      result-source = lv_reason.
      RETURN.
    ENDIF.

    " the app's own word
    ls_info = get_app_info( lv_app ).
    lv_matched = abap_false.
    LOOP AT ls_info-t_event INTO ls_rule.
      IF lv_event CP ls_rule-event.
        lv_policy = ls_rule-policy.
        lv_matched = abap_true.
        EXIT.
      ENDIF.
    ENDLOOP.
    IF lv_matched = abap_false.
      lv_policy = ls_info-default_policy.
    ENDIF.
    " in any case, as the settings' rules below - FORBIDDEN is forbidden
    lv_policy = to_lower( condense( lv_policy ) ).
    IF strictest( a = result-policy
                  b = lv_policy ) = abap_true.
      CLEAR result.
      result-policy = lv_policy.
      result-source = |the app { lv_app } classifies it { lv_policy }|.
    ENDIF.

    " the administrator's word - for the app on the screen and the one the
    " session was started with (it brought the user there)
    load( ).
    LOOP AT gt_setting INTO ls_setting WHERE kind = cs_kind-event. "#EC CI_SORTSEQ
      IF ( lv_app CP ls_setting-app OR lv_start CP ls_setting-app ) AND lv_event CP ls_setting-item.
        lv_policy = to_lower( ls_setting-value ).
        IF strictest( a = result-policy
                      b = lv_policy ) = abap_true.
          CLEAR result.
          result-policy = lv_policy.
          result-source = |the setting EVENT { ls_setting-app } { ls_setting-item } classifies it { lv_policy }|.
        ENDIF.
      ENDIF.
    ENDLOOP.

  ENDMETHOD.

  METHOD check_sensitive.

    DATA lv_path TYPE string.
    DATA lv_name TYPE string.
    DATA lv_app TYPE string.
    DATA temp28 TYPE string_table.
    DATA lv_pattern LIKE LINE OF temp28.
    DATA ls_setting LIKE LINE OF gt_setting.

    lv_path = path.
    lv_name = name.
    lv_app = to_upper( condense( app ) ).
    temp28 = get_app_info( lv_app )-t_sensitive.
    LOOP AT temp28 INTO lv_pattern.
      IF lv_path CP lv_pattern OR ( lv_name IS NOT INITIAL AND lv_name CP lv_pattern ).
        result = abap_true.
        RETURN.
      ENDIF.
    ENDLOOP.
    load( ).
    LOOP AT gt_setting INTO ls_setting WHERE kind = cs_kind-sensitive. "#EC CI_SORTSEQ
      IF lv_app CP ls_setting-app AND ( lv_path CP ls_setting-item OR ( lv_name IS NOT INITIAL AND lv_name CP ls_setting-item ) ).
        result = abap_true.
        RETURN.
      ENDIF.
    ENDLOOP.

  ENDMETHOD.

  METHOD get_handover_url.
    DATA ls_setting TYPE z2ui5_t_17.
    DATA temp29 TYPE string.
    DATA lv_base LIKE temp29.

    load( ).
    READ TABLE gt_setting INTO ls_setting WITH KEY kind = cs_kind-url. "#EC CI_SORTSEQ
    IF sy-subrc = 0 AND ls_setting-value IS NOT INITIAL.
      temp29 = ls_setting-value.
    ELSE.
      temp29 = c_default_url.
    ENDIF.
    lv_base = temp29.
    result = |{ lv_base }#/app/{ to_upper( app ) }/{ draft }|.

  ENDMETHOD.

  METHOD get_llm.

    DATA lv_item TYPE string.
    DATA ls_setting TYPE z2ui5_t_17.

    lv_item = to_upper( item ).
    IF lv_item = cs_llm-key.
      RETURN.
    ENDIF.
    load( ).
    READ TABLE gt_setting INTO ls_setting WITH KEY kind = cs_kind-llm item = lv_item. "#EC CI_SORTSEQ
    IF sy-subrc = 0.
      result = ls_setting-value.
    ENDIF.

  ENDMETHOD.

  METHOD check_llm.

    DATA lv_value TYPE string.
    DATA temp30 TYPE abap_bool.
    lv_value = to_lower( get_llm( item ) ).
    IF lv_value = `on` OR lv_value = `x` OR lv_value = `true`.
      temp30 = abap_true.
    ELSEIF lv_value = `off` OR lv_value = `-` OR lv_value = `false`.
      temp30 = abap_false.
    ELSE.
      temp30 = default_value.
    ENDIF.
    result = temp30.

  ENDMETHOD.

  METHOD set_llm.

    IF value IS INITIAL.
      remove( kind = cs_kind-llm
              app  = `*`
              item = item ).
    ELSE.
      save( kind  = cs_kind-llm
            app   = `*`
            item  = item
            value = value ).
    ENDIF.

  ENDMETHOD.

  METHOD check_llm_key.

    DATA temp8 TYPE xsdboolean.
    temp8 = boolc( get_llm_key( ) IS NOT INITIAL ).
    result = temp8.

  ENDMETHOD.

  METHOD get_llm_key.
    DATA ls_setting TYPE z2ui5_t_17.

    load( ).
    READ TABLE gt_setting INTO ls_setting WITH KEY kind = cs_kind-llm item = cs_llm-key. "#EC CI_SORTSEQ
    IF sy-subrc = 0.
      result = ls_setting-value.
    ENDIF.

  ENDMETHOD.

  METHOD get_expiry_hours.

    DATA temp31 TYPE z2ui5_if_ui5_exit=>ty_s_http_config_post.
    DATA ls_config LIKE temp31.
        DATA temp1 TYPE REF TO z2ui5_if_ui5_exit.
    CLEAR temp31.
    ls_config = temp31.
    TRY.
        temp1 = z2ui5_cl_ui5_user_exit=>get_instance( ).
        temp1->set_config_http_post( CHANGING cs_config = ls_config ).
        result = ls_config-draft_exp_time_in_hours.
      CATCH cx_root.
        CLEAR result.
    ENDTRY.
    IF result <= 0.
      result = 4.
    ENDIF.

  ENDMETHOD.

  METHOD prefix.

    " stays unbound - only its type is read (rtti_get_ref_type_name)
    DATA lo_self TYPE REF TO z2ui5_cl_agent_settings.

    result = substring_before( val = z2ui5_cl_ui5_util_context=>rtti_get_ref_type_name( lo_self )
                               sub = `CL_AGENT_SETTINGS` ).

  ENDMETHOD.

  METHOD get_admin_app.

    result = |{ prefix( ) }CL_AGENT_APP_ADMIN|.

  ENDMETHOD.

  METHOD if_app_name.

    DATA li_app TYPE REF TO z2ui5_if_app.
    result = z2ui5_cl_ui5_util_context=>rtti_get_ref_type_name( li_app ).

  ENDMETHOD.

  METHOD if_agent_app_name.

    DATA li_app TYPE REF TO z2ui5_if_agent_app.
    result = z2ui5_cl_ui5_util_context=>rtti_get_ref_type_name( li_app ).

  ENDMETHOD.

ENDCLASS.
