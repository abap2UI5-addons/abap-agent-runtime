"! The MCP endpoint of the agent addon: JSON-RPC 2.0 over the "Streamable
"! HTTP" transport of the Model Context Protocol, answered with plain JSON
"! (one POST, one application/json response - no event stream needed).
"!
"!   POST  initialize                 protocol version negotiation,
"!                                    serverInfo, capabilities.tools; answers
"!                                    an Mcp-Session-Id header
"!         notifications/*            202, no body
"!         ping                       {}
"!         tools/list                 app_list, app_start, app_describe,
"!                                    app_act with their JSON Schemas
"!         tools/call                 z2ui5_cl_agent_session
"!   GET   405 (no server-initiated stream)
"!   DELETE                           ends the MCP session (Mcp-Session-Id)
"!
"! Authentication is the SAP logon of the HTTP request - basic, OAuth,
"! certificates, principal propagation, whatever the ICF node or the HTTP
"! service is configured for. Nothing here authenticates or switches
"! users: every call runs as sy-uname, and so does the app.
"!
"! The two entry classes are thin: z2ui5_cl_agent_http (ABAP Standard,
"! if_http_extension, ICF node /sap/bc/z2ui5_agent) and
"! z2ui5_cl_agent_http_cloud (ABAP Cloud, if_http_service_extension) both
"! call run( ). handle( ) is the whole protocol without a server object.
CLASS z2ui5_cl_agent_mcp DEFINITION PUBLIC FINAL CREATE PUBLIC.

  PUBLIC SECTION.

    CONSTANTS c_server_name TYPE string VALUE `abap2ui5-agent`.
    CONSTANTS c_server_version TYPE string VALUE `1.0.0`.
    "! Characters of one tool answer - an MCP client refuses a result over
    "! about 25,000 tokens and the agent sees nothing.
    CONSTANTS c_answer_budget TYPE i VALUE 60000.
    "! Characters a field value or a table cell keeps in a fitted snapshot.
    CONSTANTS c_value_cap TYPE i VALUE 2000.

    "! The MCP revisions this endpoint speaks, newest first - it uses
    "! nothing (tools, JSON responses) that differs between them.
    CONSTANTS c_protocol_versions TYPE string VALUE `2025-11-25,2025-06-18,2025-03-26,2024-11-05`.
    "! Seconds an MCP session (Z2UI5_T_15) lives without a request.
    CONSTANTS c_session_seconds TYPE i VALUE 86400.

    TYPES:
      BEGIN OF ty_s_header,
        name  TYPE string,
        value TYPE string,
      END OF ty_s_header.
    TYPES ty_t_header TYPE STANDARD TABLE OF ty_s_header WITH DEFAULT KEY.

    TYPES:
      "! The parts of an HTTP request the protocol reads. Header values as
      "! sent, empty when absent.
      BEGIN OF ty_s_request,
        method           TYPE string,
        body             TYPE string,
        content_type     TYPE string,
        origin           TYPE string,
        referer          TYPE string,
        host             TYPE string,
        session_id       TYPE string,
        protocol_version TYPE string,
      END OF ty_s_request.

    TYPES:
      BEGIN OF ty_s_response,
        status   TYPE i,
        reason   TYPE string,
        body     TYPE string,
        t_header TYPE ty_t_header,
      END OF ty_s_response.

    "! The HTTP entry: on ABAP Standard pass the ICF server object
    "! (if_http_extension~handle_request), on ABAP Cloud request and
    "! response (if_http_service_extension~handle_request).
    CLASS-METHODS run
      IMPORTING
        server TYPE REF TO object OPTIONAL
        req    TYPE REF TO object OPTIONAL
        res    TYPE REF TO object OPTIONAL
          PREFERRED PARAMETER server.

    "! One HTTP request of the protocol -&gt; its response.
    METHODS handle
      IMPORTING
        is_request    TYPE ty_s_request
      RETURNING
        VALUE(result) TYPE ty_s_response.

    "! The tools and their input schemas, as the result of tools/list.
    CLASS-METHODS get_tools
      RETURNING
        VALUE(result) TYPE string.

  PROTECTED SECTION.

  PRIVATE SECTION.

    CONSTANTS:
      BEGIN OF cs_error,
        parse            TYPE i VALUE -32700,
        invalid_request  TYPE i VALUE -32600,
        method_not_found TYPE i VALUE -32601,
        invalid_params   TYPE i VALUE -32602,
        internal         TYPE i VALUE -32603,
      END OF cs_error.

    DATA ms_request TYPE ty_s_request.
    DATA mv_client TYPE string.
    DATA mt_header TYPE ty_t_header.

    METHODS message
      IMPORTING
        io_json       TYPE REF TO z2ui5_if_agent_ajs
        path          TYPE string
      RETURNING
        VALUE(result) TYPE string.

    METHODS initialize
      IMPORTING
        io_json       TYPE REF TO z2ui5_if_agent_ajs
        path          TYPE string
      RETURNING
        VALUE(result) TYPE string.

    METHODS tools_call
      IMPORTING
        io_json       TYPE REF TO z2ui5_if_agent_ajs
        path          TYPE string
      EXPORTING
        error_code    TYPE i
        error_text    TYPE string
        VALUE(result) TYPE string.

    "! Names the audit entries after the session's client. Answers false
    "! for a session id this endpoint does not know (ended, expired, another
    "! user's, too long) - true without one.
    METHODS client_of_session
      RETURNING
        VALUE(result) TYPE abap_bool.

    CLASS-METHODS rpc_result
      IMPORTING
        id            TYPE string
        result        TYPE string
      RETURNING
        VALUE(rv_out) TYPE string.

    CLASS-METHODS rpc_error
      IMPORTING
        id            TYPE string
        code          TYPE i
        text          TYPE string
      RETURNING
        VALUE(rv_out) TYPE string.

    CLASS-METHODS tool_result
      IMPORTING
        text          TYPE string
        is_error      TYPE abap_bool
        note          TYPE string OPTIONAL
      RETURNING
        VALUE(result) TYPE string.

    "! A snapshot that fits one tool answer (c_answer_budget characters):
    "! long values cut to c_value_cap and read-only, then rows dropped from
    "! the end of the largest table - note says what was cut. As
    "! mcp-server's fitSnapshot (lib/budget.mjs).
    CLASS-METHODS fit_snapshot
      IMPORTING
        json   TYPE string
      EXPORTING
        result TYPE string
        note   TYPE string.

    CLASS-METHODS http_error
      IMPORTING
        status        TYPE i
        reason        TYPE string
        code          TYPE i
        text          TYPE string
      RETURNING
        VALUE(result) TYPE ty_s_response.

    CLASS-METHODS check_version
      IMPORTING
        version       TYPE string
      RETURNING
        VALUE(result) TYPE abap_bool.

ENDCLASS.


CLASS z2ui5_cl_agent_mcp IMPLEMENTATION.

  METHOD run.

    DATA lo_http TYPE REF TO z2ui5_cl_ui5_util_http.
    DATA ls_response TYPE ty_s_response.

    DATA temp37 TYPE REF TO z2ui5_cl_ui5_util_http.
        DATA temp38 TYPE ty_s_request.
        DATA ls_request LIKE temp38.
        DATA temp39 TYPE REF TO z2ui5_cl_agent_mcp.
        DATA lx TYPE REF TO cx_root.
    DATA ls_header LIKE LINE OF ls_response-t_header.
    IF server IS BOUND.
      temp37 = z2ui5_cl_ui5_util_http=>factory( server ).
    ELSE.
      temp37 = z2ui5_cl_ui5_util_http=>factory_cloud( req = req res = res ).
    ENDIF.
    lo_http = temp37.
    TRY.
        CLEAR temp38.
        temp38-method = to_upper( lo_http->get_method( ) ).
        temp38-body = lo_http->get_cdata( ).
        temp38-content_type = lo_http->get_header_field( `content-type` ).
        temp38-origin = lo_http->get_header_field( `origin` ).
        temp38-referer = lo_http->get_header_field( `referer` ).
        temp38-host = lo_http->get_header_field( `host` ).
        temp38-session_id = lo_http->get_header_field( `mcp-session-id` ).
        temp38-protocol_version = lo_http->get_header_field( `mcp-protocol-version` ).
        ls_request = temp38.
        CREATE OBJECT temp39 TYPE z2ui5_cl_agent_mcp.
        ls_response = temp39->handle( ls_request ).
        " the sessions and the audit log are written in this LUW
        COMMIT WORK.
      CATCH cx_root INTO lx.
        ls_response = http_error( status = 500
                                  reason = `Internal Server Error`
                                  code   = cs_error-internal
                                  text   = lx->get_text( ) ).
    ENDTRY.

    lo_http->set_status( code   = ls_response-status
                         reason = ls_response-reason ).
    LOOP AT ls_response-t_header INTO ls_header.
      lo_http->set_header_field( n = ls_header-name
                                 v = ls_header-value ).
    ENDLOOP.
    lo_http->set_cdata( ls_response-body ).

  ENDMETHOD.

  METHOD http_error.
    DATA temp22 TYPE z2ui5_cl_agent_mcp=>ty_t_header.
    DATA temp23 LIKE LINE OF temp22.

    CLEAR result.
    result-status = status.
    result-reason = reason.
    result-body = rpc_error( id = `null`
code = code
text = text ).
    CLEAR temp22.
    temp23-name = `Content-Type`.
    temp23-value = `application/json`.
    INSERT temp23 INTO TABLE temp22.
    result-t_header = temp22.

  ENDMETHOD.

  METHOD check_version.

    TYPES temp1 TYPE STANDARD TABLE OF string WITH DEFAULT KEY.
DATA lt_version TYPE temp1.
    DATA temp40 LIKE sy-subrc.
    DATA temp2 TYPE xsdboolean.
    SPLIT c_protocol_versions AT `,` INTO TABLE lt_version.
    READ TABLE lt_version WITH KEY table_line = version TRANSPORTING NO FIELDS.
    temp40 = sy-subrc.
    temp2 = boolc( temp40 = 0 ).
    result = temp2. "#EC CI_SORTSEQ

  ENDMETHOD.

  METHOD handle.

    DATA lt_out TYPE string_table.
    DATA lv_method TYPE string.
      DATA temp41 TYPE z2ui5_t_15-id.
      DATA lv_session LIKE temp41.
      DATA temp24 TYPE z2ui5_cl_agent_mcp=>ty_t_header.
      DATA temp25 LIKE LINE OF temp24.
    DATA lv_media_type TYPE string.
    DATA lv_semicolon TYPE i.
        DATA temp42 TYPE REF TO z2ui5_if_agent_ajs.
        DATA lo_json LIKE temp42.
      DATA lv_initialize LIKE abap_false.
        DATA lv_messages TYPE i.
        DATA temp3 TYPE xsdboolean.
      DATA lv_count TYPE i.
        DATA lv_out TYPE string.
      DATA temp43 TYPE z2ui5_cl_agent_mcp=>ty_s_header.

    ms_request = is_request.
    lv_method = to_upper( is_request-method ).

    " a browser page must not drive the endpoint with the user's SSO
    " cookies: an Origin (or Referer) of another host is refused, the same
    " rule abap2UI5 applies to its own POSTs - on every method, the DELETE
    " that ends an MCP session included
    IF z2ui5_cl_ui5_http_handler=>_check_csrf_rejected( active  = abap_true
                                                        origin  = is_request-origin
                                                        referer = is_request-referer
                                                        host    = is_request-host ) = abap_true.
      result = http_error( status = 403
                           reason = `Forbidden`
                           code   = cs_error-invalid_request
                           text   = `cross-origin request refused - the Origin does not match the host of this endpoint` ).
      RETURN.
    ENDIF.

    IF lv_method = `DELETE`.
      temp41 = is_request-session_id.
      lv_session = temp41.
      " an id longer than the column is none - cut to it, an id with
      " anything appended would end the session of its prefix
      IF is_request-session_id IS NOT INITIAL AND lv_session = is_request-session_id.
        DELETE FROM z2ui5_t_15 WHERE id = lv_session AND uname = sy-uname.
      ENDIF.
      CLEAR result.
      result-status = 200.
      result-reason = `OK`.
      RETURN.
    ENDIF.
    IF lv_method <> `POST`.
      " no server-initiated stream: everything is answered on the POST
      CLEAR result.
      result-status = 405.
      result-reason = `Method Not Allowed`.
      CLEAR temp24.
      temp25-name = `Allow`.
      temp25-value = `POST, DELETE`.
      INSERT temp25 INTO TABLE temp24.
      result-t_header = temp24.
      RETURN.
    ENDIF.

    " the media type itself, not a substring: text/plain;application/json
    " is a simple request a page may send cross-site without a preflight
    lv_media_type = to_lower( is_request-content_type ).
    lv_semicolon = find( val = lv_media_type
                               sub = `;` ).
    IF lv_semicolon >= 0.
      lv_media_type = substring( val = lv_media_type
                                 len = lv_semicolon ).
    ENDIF.
    IF condense( lv_media_type ) <> `application/json`.
      result = http_error( status = 415
                           reason = `Unsupported Media Type`
                           code   = cs_error-invalid_request
                           text   = `send the JSON-RPC message as Content-Type: application/json` ).
      RETURN.
    ENDIF.
    IF is_request-protocol_version IS NOT INITIAL AND check_version( is_request-protocol_version ) = abap_false.
      result = http_error( status = 400
                           reason = `Bad Request`
                           code   = cs_error-invalid_request
                           text   = |unsupported MCP-Protocol-Version { z2ui5_cl_agent_viewxml=>echo( is_request-protocol_version ) } - this endpoint speaks { c_protocol_versions }| ).
      RETURN.
    ENDIF.

    TRY.
        temp42 ?= z2ui5_cl_agent_ajs=>parse( iv_json = is_request-body iv_keep_item_order = abap_true ).
        lo_json = temp42.
      CATCH cx_root.
        result = http_error( status = 400
                             reason = `Bad Request`
                             code   = cs_error-parse
                             text   = `parse error - the body is not JSON` ).
        RETURN.
    ENDTRY.

    " a session this endpoint ended (DELETE, a day unused) or never had:
    " 404, so the client starts a new one (Streamable HTTP) - accepted
    " silently, the client never learned, and its calls went into the audit
    " log without its name. An initialize carries no session to check.
    IF client_of_session( ) = abap_false.
      lv_initialize = abap_false.
      IF lo_json->get_node_type( `/` ) = z2ui5_if_agent_ajs_types=>node_type-array.
        lv_messages = lines( lo_json->members( `/` ) ).
        DO lv_messages TIMES.
          IF lo_json->get_string( |/{ sy-index }/method| ) = `initialize`.
            lv_initialize = abap_true.
          ENDIF.
        ENDDO.
      ELSE.
        temp3 = boolc( lo_json->get_string( `/method` ) = `initialize` ).
        lv_initialize = temp3.
      ENDIF.
      IF lv_initialize = abap_false.
        result = http_error( status = 404
                             reason = `Not Found`
                             code   = cs_error-invalid_request
                             text   = `unknown or ended MCP session - send initialize without Mcp-Session-Id to start a new one` ).
        RETURN.
      ENDIF.
    ENDIF.

    IF lo_json->get_node_type( `/` ) = z2ui5_if_agent_ajs_types=>node_type-array.
      " a batch (2025-03-26): every message answered, notifications not
      lv_count = lines( lo_json->members( `/` ) ).
      IF lv_count = 0.
        result = http_error( status = 400
                             reason = `Bad Request`
                             code   = cs_error-invalid_request
                             text   = `an empty batch is no request` ).
        RETURN.
      ENDIF.
      DO lv_count TIMES.
        lv_out = message( io_json = lo_json
                                path    = |/{ sy-index }| ).
        " each message its own LUW: the app roundtrip of a later tool call
        " (abap2UI5 rolls back around main( )) would take this one's session
        " and audit entries with it
        COMMIT WORK.
        IF lv_out IS NOT INITIAL.
          INSERT lv_out INTO TABLE lt_out.
        ENDIF.
      ENDDO.
      IF lt_out IS NOT INITIAL.
        result-body = |[{ concat_lines_of( table = lt_out
                                           sep   = `,` ) }]|.
      ENDIF.
    ELSE.
      result-body = message( io_json = lo_json
                             path    = `` ).
    ENDIF.

    IF result-body IS INITIAL.
      " only notifications and responses: accepted, nothing to answer
      result-status = 202.
      result-reason = `Accepted`.
    ELSE.
      result-status = 200.
      result-reason = `OK`.
      CLEAR temp43.
      temp43-name = `Content-Type`.
      temp43-value = `application/json`.
      INSERT temp43 INTO TABLE result-t_header.
    ENDIF.
    INSERT LINES OF mt_header INTO TABLE result-t_header.

  ENDMETHOD.

  METHOD client_of_session.
    DATA temp44 TYPE z2ui5_t_15-id.
    DATA lv_session LIKE temp44.
    DATA lv_client TYPE c LENGTH 60.
    DATA lv_changed TYPE timestampl.
      DATA lv_now TYPE timestampl.

    " the client of an initialized MCP session names the audit entries
    IF ms_request-session_id IS INITIAL.
      result = abap_true.
      RETURN.
    ENDIF.
    temp44 = ms_request-session_id.
    lv_session = temp44.
    " a longer id is unknown, never the session of its first 32 characters
    IF lv_session <> ms_request-session_id.
      RETURN.
    ENDIF.
    SELECT SINGLE mcp_client changed_at FROM z2ui5_t_15 INTO (lv_client, lv_changed) WHERE id = lv_session AND uname = sy-uname.
    IF sy-subrc = 0.
      lv_now = z2ui5_cl_ui5_util_context=>time_get_timestampl( ).
      " unused for longer than a session lives: ended here, whether or not an
      " initialize has deleted the row since - the client gets its 404
      IF lv_changed < z2ui5_cl_ui5_util_context=>time_subtract_seconds( time    = lv_now
                                                                        seconds = c_session_seconds ).
        DELETE FROM z2ui5_t_15 WHERE id = lv_session AND uname = sy-uname.
        COMMIT WORK.
        RETURN.
      ENDIF.
      result = abap_true.
      mv_client = lv_client.
      " in use: kept - the cleanup at initialize goes by changed_at, and a
      " client connected for more than a day lost its row and its name in
      " the audit. Written at most once an hour, not on every request.
      IF lv_changed < z2ui5_cl_ui5_util_context=>time_subtract_seconds( time    = lv_now
                                                                        seconds = 3600 ).
        UPDATE z2ui5_t_15 SET changed_at = lv_now WHERE id = lv_session AND uname = sy-uname.
        " at once: an app start's roundtrip rolls back before main( )
        COMMIT WORK.
      ENDIF.
    ENDIF.

  ENDMETHOD.

  METHOD message.

    DATA lv_id TYPE string VALUE `null`.
    DATA lv_code TYPE i.
    DATA lv_text TYPE string.

    DATA temp45 TYPE string.
    DATA lv_has_id LIKE abap_false.
    DATA lv_method TYPE string.
            DATA lv_result TYPE string.
            DATA temp46 TYPE string.
        DATA lx TYPE REF TO cx_root.
    IF path IS INITIAL.
      temp45 = `/`.
    ELSE.
      temp45 = path.
    ENDIF.
    IF io_json->get_node_type( temp45 ) <> z2ui5_if_agent_ajs_types=>node_type-object.
      result = rpc_error( id   = lv_id
                          code = cs_error-invalid_request
                          text = `invalid request - a JSON-RPC message is an object` ).
      RETURN.
    ENDIF.

    lv_has_id = abap_false.
    CASE io_json->get_node_type( |{ path }/id| ).
      WHEN z2ui5_if_agent_ajs_types=>node_type-string.
        lv_id = z2ui5_cl_agent_viewxml=>json_string( io_json->get( |{ path }/id| ) ).
        lv_has_id = abap_true.
      WHEN z2ui5_if_agent_ajs_types=>node_type-number.
        lv_id = io_json->get( |{ path }/id| ).
        lv_has_id = abap_true.
    ENDCASE.

    IF io_json->get_string( |{ path }/jsonrpc| ) <> `2.0`.
      result = rpc_error( id   = lv_id
                          code = cs_error-invalid_request
                          text = `invalid request - jsonrpc must be "2.0"` ).
      RETURN.
    ENDIF.
    IF io_json->get_node_type( |{ path }/method| ) <> z2ui5_if_agent_ajs_types=>node_type-string.
      IF io_json->exists( |{ path }/result| ) = abap_true OR io_json->exists( |{ path }/error| ) = abap_true.
        " a response of the client - nothing was asked, nothing to answer
        RETURN.
      ENDIF.
      result = rpc_error( id   = lv_id
                          code = cs_error-invalid_request
                          text = `invalid request - method is missing` ).
      RETURN.
    ENDIF.
    lv_method = io_json->get( |{ path }/method| ).

    IF lv_has_id = abap_false AND io_json->exists( |{ path }/id| ) = abap_true.
      " an id that is null, a boolean, an object or an array: a request
      " all the same (MCP ids are strings or numbers) - answered, not
      " silently taken for a notification
      result = rpc_error( id   = lv_id
                          code = cs_error-invalid_request
                          text = `invalid request - id must be a string or a number` ).
      RETURN.
    ENDIF.
    IF lv_has_id = abap_false.
      " a notification (notifications/initialized, notifications/cancelled,
      " ...): accepted and never answered
      RETURN.
    ENDIF.

    TRY.
        CASE lv_method.
          WHEN `initialize`.
            result = rpc_result( id     = lv_id
                                 result = initialize( io_json = io_json
                                                      path    = path ) ).
          WHEN `ping`.
            result = rpc_result( id     = lv_id
                                 result = `{}` ).
          WHEN `tools/list`.
            result = rpc_result( id     = lv_id
                                 result = get_tools( ) ).
          WHEN `tools/call`.
            tools_call( EXPORTING io_json    = io_json
                                  path       = path
                        IMPORTING error_code = lv_code
                                  error_text = lv_text
                                  result     = lv_result ).
            IF lv_code IS NOT INITIAL.
              temp46 = rpc_error( id = lv_id code = lv_code text = lv_text ).
            ELSE.
              temp46 = rpc_result( id = lv_id result = lv_result ).
            ENDIF.
            result = temp46.
          WHEN OTHERS.
            result = rpc_error( id   = lv_id
                                code = cs_error-method_not_found
                                text = |method not found: { z2ui5_cl_agent_viewxml=>echo( lv_method ) } - this endpoint offers initialize, ping, tools/list and tools/call| ).
        ENDCASE.
      CATCH cx_root INTO lx.
        result = rpc_error( id   = lv_id
                            code = cs_error-internal
                            text = lx->get_text( ) ).
    ENDTRY.

  ENDMETHOD.

  METHOD initialize.

    DATA ls_row TYPE z2ui5_t_15.

    TYPES temp2 TYPE STANDARD TABLE OF string WITH DEFAULT KEY.
DATA lt_version TYPE temp2.
    DATA lv_requested TYPE string.
    DATA temp47 TYPE string.
    DATA temp48 TYPE string.
    DATA temp26 TYPE string.
    DATA lv_version LIKE temp26.
    DATA lv_name TYPE string.
    DATA lv_client_version TYPE string.
        DATA temp49 TYPE z2ui5_cl_agent_mcp=>ty_s_header.
        DATA lv_limit TYPE timestampl.
    DATA temp50 TYPE string.
    DATA lv_state LIKE temp50.
    DATA lv_instructions TYPE string.
    SPLIT c_protocol_versions AT `,` INTO TABLE lt_version.
    lv_requested = io_json->get_string( |{ path }/params/protocolVersion| ).
    CLEAR temp47.
    READ TABLE lt_version INTO temp48 INDEX 1.
    IF sy-subrc = 0.
      temp47 = temp48.
    ENDIF.
    IF check_version( lv_requested ) = abap_true.
      temp26 = lv_requested.
    ELSE.
      temp26 = temp47.
    ENDIF.
    lv_version = temp26.
    lv_name = io_json->get_string( |{ path }/params/clientInfo/name| ).
    lv_client_version = io_json->get_string( |{ path }/params/clientInfo/version| ).
    mv_client = condense( |{ lv_name } { lv_client_version }| ).

    TRY.
        CLEAR ls_row.
        ls_row-id = z2ui5_cl_ui5_util_context=>uuid_get_c32( ).
        ls_row-uname = sy-uname.
        ls_row-mcp_client = mv_client.
        ls_row-protocol = lv_version.
        ls_row-created_at = z2ui5_cl_ui5_util_context=>time_get_timestampl( ).
        ls_row-changed_at = z2ui5_cl_ui5_util_context=>time_get_timestampl( ).
        INSERT z2ui5_t_15 FROM ls_row.
        CLEAR temp49.
        temp49-name = `Mcp-Session-Id`.
        temp49-value = ls_row-id.
        INSERT temp49 INTO TABLE mt_header.
        " MCP sessions older than a day are gone
        lv_limit = z2ui5_cl_ui5_util_context=>time_subtract_seconds( time    = ls_row-created_at
                                                                           seconds = c_session_seconds ).
        DELETE FROM z2ui5_t_15 WHERE changed_at < lv_limit.
      CATCH cx_root ##NO_HANDLER.
        " the session id is optional - without it the client name stays
        " out of the audit log of later requests
    ENDTRY.

    IF z2ui5_cl_agent_settings=>check_enabled( ) = abap_true.
      temp50 = `The endpoint is enabled.`.
    ELSE.
      temp50 = |The endpoint is DISABLED on this system - every tool call is refused until an administrator | && |enables it (app { z2ui5_cl_agent_settings=>get_admin_app( ) }).|.
    ENDIF.
    lv_state = temp50.
    lv_instructions = |Operate the abap2UI5 apps of this SAP system as the SAP user { sy-uname }, through the apps' own logic | &&
                            |and authority checks. app_list names the apps enabled for agents; app_start answers with an agent | &&
                            |snapshot (fields, actions, tables, messages); app_act fills fields and fires one event, and answers | &&
                            |with the next snapshot - always continue with its session. Actions marked policy "confirm" or | &&
                            |"forbidden" are never fired by an agent: for confirm, app_act answers with a URL that hands the | &&
                            |screen over to the user. Every call is audited. { lv_state }|.

    result = |\{"protocolVersion":{ z2ui5_cl_agent_viewxml=>json_string( lv_version ) }| &&
             |,"capabilities":\{"tools":\{"listChanged":false\}\}| &&
             |,"serverInfo":\{"name":{ z2ui5_cl_agent_viewxml=>json_string( c_server_name ) }| &&
             |,"title":"abap2UI5 agent","version":{ z2ui5_cl_agent_viewxml=>json_string( c_server_version ) }\}| &&
             |,"instructions":{ z2ui5_cl_agent_viewxml=>json_string( lv_instructions ) }\}|.

  ENDMETHOD.

  METHOD tools_call.

    DATA ls_result TYPE z2ui5_cl_agent_session=>ty_s_result.
    DATA lv_values TYPE string.
    DATA lv_args TYPE string.
    DATA lv_name TYPE string.
    DATA lv_base TYPE string.
    DATA lv_args_type TYPE z2ui5_if_agent_ajs_types=>ty_node_type.
    DATA temp51 TYPE string.
    DATA lv_known LIKE temp51.
      DATA temp52 TYPE string_table.
      DATA lv_member LIKE LINE OF temp52.
    DATA temp53 TYPE string_table.
    DATA lt_string LIKE temp53.
    DATA lv_key LIKE LINE OF lt_string.
      DATA lv_type TYPE z2ui5_if_agent_ajs_types=>ty_node_type.
    DATA temp55 TYPE string_table.
    DATA lt_number LIKE temp55.
          DATA lx_values TYPE REF TO z2ui5_cx_agent_ajs_error.
          DATA lx_args TYPE REF TO z2ui5_cx_agent_ajs_error.
    DATA temp57 TYPE string.
    DATA lv_row LIKE temp57.
    DATA temp58 TYPE string.
    DATA lv_max_rows LIKE temp58.
    DATA lo_session TYPE REF TO z2ui5_cl_agent_session.
    DATA lv_fitted TYPE string.
    DATA lv_note TYPE string.

    CLEAR result.
    CLEAR error_code.
    lv_name = io_json->get_string( |{ path }/params/name| ).
    lv_base = |{ path }/params/arguments|.
    lv_args_type = io_json->get_node_type( lv_base ).
    IF lv_args_type IS NOT INITIAL AND lv_args_type <> z2ui5_if_agent_ajs_types=>node_type-object
        AND lv_args_type <> z2ui5_if_agent_ajs_types=>node_type-null.
      error_code = cs_error-invalid_params.
      error_text = `invalid params - arguments is an object`.
      RETURN.
    ENDIF.

    " an argument the tool does not take is refused, not dropped:
    " app_act { value: {...}, event } fired the event without the edits
    CASE lv_name.
      WHEN `app_list`.
        temp51 = `,filter,`.
      WHEN `app_start`.
        temp51 = `,app,values,max_rows,`.
      WHEN `app_describe`.
        temp51 = `,session,max_rows,`.
      WHEN `app_act`.
        temp51 = `,session,values,event,args,row,max_rows,`.
    ENDCASE.
    lv_known = temp51.
    IF lv_known IS NOT INITIAL AND lv_args_type = z2ui5_if_agent_ajs_types=>node_type-object.
      temp52 = io_json->members( lv_base ).
      LOOP AT temp52 INTO lv_member.
        IF find( val = lv_known
                 sub = |,{ lv_member },| ) < 0.
          result = tool_result( text     = |{ lv_name } has no argument '{ z2ui5_cl_agent_viewxml=>echo( lv_member ) }' - | &&
                                           |its arguments: { condense( translate( val  = lv_known
                                                                                   from = `,`
                                                                                   to   = ` ` ) ) }|
                                is_error = abap_true ).
          RETURN.
        ENDIF.
      ENDLOOP.
    ENDIF.

    " the schema is documentation to the client, not a gate on the wire:
    " every argument is checked for its type before it is used
    CLEAR temp53.
    INSERT `filter` INTO TABLE temp53.
    INSERT `app` INTO TABLE temp53.
    INSERT `session` INTO TABLE temp53.
    INSERT `event` INTO TABLE temp53.
    lt_string = temp53.
    LOOP AT lt_string INTO lv_key.
      lv_type = io_json->get_node_type( |{ lv_base }/{ lv_key }| ).
      IF lv_type IS NOT INITIAL AND lv_type <> z2ui5_if_agent_ajs_types=>node_type-string AND lv_type <> z2ui5_if_agent_ajs_types=>node_type-null.
        result = tool_result( text     = |{ lv_key } must be a string|
                              is_error = abap_true ).
        RETURN.
      ENDIF.
    ENDLOOP.
    CLEAR temp55.
    INSERT `max_rows` INTO TABLE temp55.
    INSERT `row` INTO TABLE temp55.
    lt_number = temp55.
    LOOP AT lt_number INTO lv_key.
      lv_type = io_json->get_node_type( |{ lv_base }/{ lv_key }| ).
      IF lv_type IS NOT INITIAL AND lv_type <> z2ui5_if_agent_ajs_types=>node_type-number AND lv_type <> z2ui5_if_agent_ajs_types=>node_type-null.
        result = tool_result( text     = |{ lv_key } must be a number|
                              is_error = abap_true ).
        RETURN.
      ENDIF.
    ENDLOOP.
    lv_type = io_json->get_node_type( |{ lv_base }/values| ).
    IF lv_type = z2ui5_if_agent_ajs_types=>node_type-object.
      TRY.
          lv_values = io_json->slice( |{ lv_base }/values| )->stringify( ).
        CATCH z2ui5_cx_agent_ajs_error INTO lx_values.
          result = tool_result( text     = |values: { lx_values->get_text( ) }|
                                is_error = abap_true ).
          RETURN.
      ENDTRY.
    ELSEIF lv_type IS NOT INITIAL AND lv_type <> z2ui5_if_agent_ajs_types=>node_type-null.
      result = tool_result( text     = `values is an object: { "<field id, path or name>": value }`
                            is_error = abap_true ).
      RETURN.
    ENDIF.
    lv_type = io_json->get_node_type( |{ lv_base }/args| ).
    IF lv_type = z2ui5_if_agent_ajs_types=>node_type-array.
      TRY.
          lv_args = io_json->slice( |{ lv_base }/args| )->stringify( ).
        CATCH z2ui5_cx_agent_ajs_error INTO lx_args.
          result = tool_result( text     = |args: { lx_args->get_text( ) }|
                                is_error = abap_true ).
          RETURN.
      ENDTRY.
    ELSEIF lv_type IS NOT INITIAL AND lv_type <> z2ui5_if_agent_ajs_types=>node_type-null.
      result = tool_result( text     = `args is an array, positional to the action's args (null where the client should fill in the value)`
                            is_error = abap_true ).
      RETURN.
    ENDIF.

    IF io_json->get_node_type( |{ lv_base }/row| ) = z2ui5_if_agent_ajs_types=>node_type-number.
      temp57 = io_json->get( |{ lv_base }/row| ).
    ELSE.
      CLEAR temp57.
    ENDIF.
    lv_row = temp57.
    IF io_json->get_node_type( |{ lv_base }/max_rows| ) = z2ui5_if_agent_ajs_types=>node_type-number.
      temp58 = io_json->get( |{ lv_base }/max_rows| ).
    ELSE.
      CLEAR temp58.
    ENDIF.
    lv_max_rows = temp58.
    CREATE OBJECT lo_session TYPE z2ui5_cl_agent_session EXPORTING CLIENT = mv_client.

    CASE lv_name.
      WHEN `app_list`.
        ls_result = lo_session->app_list( io_json->get_string( |{ lv_base }/filter| ) ).
      WHEN `app_start`.
        ls_result = lo_session->app_start( app      = io_json->get_string( |{ lv_base }/app| )
                                           values   = lv_values
                                           max_rows = lv_max_rows ).
      WHEN `app_describe`.
        ls_result = lo_session->app_describe( session  = io_json->get_string( |{ lv_base }/session| )
                                              max_rows = lv_max_rows ).
      WHEN `app_act`.
        ls_result = lo_session->app_act( session  = io_json->get_string( |{ lv_base }/session| )
                                         values   = lv_values
                                         event    = io_json->get_string( |{ lv_base }/event| )
                                         args     = lv_args
                                         row      = lv_row
                                         max_rows = lv_max_rows ).
      WHEN OTHERS.
        error_code = cs_error-invalid_params.
        error_text = |unknown tool: { z2ui5_cl_agent_viewxml=>echo( lv_name ) } - this endpoint offers app_list, app_start, app_describe and app_act|.
        RETURN.
    ENDCASE.

    IF ls_result-is_error = abap_true OR lv_name = `app_list`.
      result = tool_result( text     = ls_result-text
                            is_error = ls_result-is_error ).
      RETURN.
    ENDIF.
    " a 120 KB TextArea or many wide rows went over the client's cap, and
    " the agent saw nothing
    fit_snapshot( EXPORTING json   = ls_result-text
                  IMPORTING result = lv_fitted
                            note   = lv_note ).
    result = tool_result( text     = lv_fitted
                          is_error = abap_false
                          note     = lv_note ).

  ENDMETHOD.

  METHOD fit_snapshot.

    TYPES:
      BEGIN OF ty_s_short,
        id   TYPE string,
        rows TYPE i,
      END OF ty_s_short.
    DATA lt_note TYPE string_table.
    DATA lt_cut TYPE string_table.
    DATA lt_cols TYPE string_table.
    DATA lt_keep TYPE string_table.
    TYPES temp3 TYPE STANDARD TABLE OF ty_s_short WITH DEFAULT KEY.
DATA lt_short TYPE temp3.
        DATA temp59 TYPE REF TO z2ui5_if_agent_ajs.
        DATA lo_json LIKE temp59.
          DATA lv_field TYPE string.
            DATA lv_value TYPE string.
          DATA temp60 LIKE LINE OF lt_note.
        DATA lv_tables TYPE i.
          DATA lv_table TYPE string.
          DATA lv_rows TYPE i.
            DATA lv_row TYPE string.
            DATA temp61 TYPE string_table.
            DATA lv_col LIKE LINE OF temp61.
                DATA temp62 LIKE sy-subrc.
                DATA temp63 LIKE sy-subrc.
              DATA lv_cell TYPE string.
              DATA temp64 LIKE sy-subrc.
              DATA temp65 LIKE sy-subrc.
            DATA temp66 LIKE LINE OF lt_note.
          DATA lv_big TYPE i.
          DATA lv_big_len TYPE i.
              DATA lv_len TYPE i.
          DATA lv_keep_rows TYPE i.
          DATA lv_short_id TYPE string.
          FIELD-SYMBOLS <short> TYPE ty_s_short.
            DATA temp67 TYPE ty_s_short.
        DATA ls_short LIKE LINE OF lt_short.
          DATA temp68 LIKE LINE OF lt_note.

    result = json.
    CLEAR note.
    IF strlen( json ) <= c_answer_budget.
      RETURN.
    ENDIF.
    TRY.
        temp59 ?= z2ui5_cl_agent_ajs=>parse( iv_json = json iv_keep_item_order = abap_true ).
        lo_json = temp59.
        DO lines( lo_json->members( `/fields` ) ) TIMES.
          lv_field = |/fields/{ sy-index }|.
          IF lo_json->get_node_type( |{ lv_field }/value| ) = z2ui5_if_agent_ajs_types=>node_type-string.
            lv_value = lo_json->get_string( |{ lv_field }/value| ).
            IF strlen( lv_value ) > c_value_cap.
              lo_json->set_string( iv_path = |{ lv_field }/value|
                                   iv_val  = z2ui5_cl_agent_viewxml=>cut( val = lv_value
                                                                          len = c_value_cap ) && `...` ).
              lo_json->set_boolean( iv_path = |{ lv_field }/editable|
                                    iv_val  = abap_false ).
              INSERT lo_json->get_string( |{ lv_field }/id| ) INTO TABLE lt_cut.
            ENDIF.
          ENDIF.
        ENDDO.
        IF lt_cut IS NOT INITIAL.
          temp60 = |the values of { concat_lines_of( table = lt_cut
sep = `, ` ) } are cut to { c_value_cap } characters and read-only in this answer|.
          INSERT temp60
                 INTO TABLE lt_note.
        ENDIF.

        lv_tables = lines( lo_json->members( `/tables` ) ).
        DO lv_tables TIMES.
          lv_table = |/tables/{ sy-index }|.
          CLEAR lt_cols.
          lv_rows = lines( lo_json->members( |{ lv_table }/rows| ) ).
          DO lv_rows TIMES.
            lv_row = |{ lv_table }/rows/{ sy-index }|.
            temp61 = lo_json->members( lv_row ).
            LOOP AT temp61 INTO lv_col.
              IF lo_json->get_node_type( |{ lv_row }/{ lv_col }| ) <> z2ui5_if_agent_ajs_types=>node_type-string.
                CONTINUE.
              ENDIF.
              lv_value = lo_json->get_string( |{ lv_row }/{ lv_col }| ).
              IF strlen( lv_value ) > c_value_cap.
                lo_json->set_string( iv_path = |{ lv_row }/{ lv_col }|
                                     iv_val  = z2ui5_cl_agent_viewxml=>cut( val = lv_value
                                                                            len = c_value_cap ) && `...` ).
                temp63 = sy-subrc.
                READ TABLE lt_cols WITH KEY table_line = lv_col TRANSPORTING NO FIELDS.
                temp62 = sy-subrc.
                sy-subrc = temp63.
                IF NOT temp62 = 0.
                  INSERT lv_col INTO TABLE lt_cols.
                ENDIF.
              ENDIF.
            ENDLOOP.
          ENDDO.
          IF lt_cols IS NOT INITIAL.
            CLEAR lt_keep.
            DO lines( lo_json->members( |{ lv_table }/editableCells| ) ) TIMES.
              lv_cell = lo_json->get_string( |{ lv_table }/editableCells/{ sy-index }| ).
              temp65 = sy-subrc.
              READ TABLE lt_cols WITH KEY table_line = lv_cell TRANSPORTING NO FIELDS.
              temp64 = sy-subrc.
              sy-subrc = temp65.
              IF NOT temp64 = 0.
                INSERT lv_cell INTO TABLE lt_keep.
              ENDIF.
            ENDDO.
            lo_json->set( iv_path         = |{ lv_table }/editableCells|
                          iv_val          = lt_keep
                          iv_ignore_empty = abap_false ).
            temp66 = |table { lo_json->get_string( |{ lv_table }/id| ) }: cells of { concat_lines_of( table = lt_cols
sep = `, ` ) } | &&
|are cut to { c_value_cap } characters and not editable in this answer|.
            INSERT temp66 INTO TABLE lt_note.
          ENDIF.
        ENDDO.

        " then rows from the end of the largest table, halved until it fits
        WHILE strlen( lo_json->stringify( ) ) > c_answer_budget.
          lv_big = 0.
          lv_big_len = 0.
          DO lv_tables TIMES.
            lv_rows = lines( lo_json->members( |/tables/{ sy-index }/rows| ) ).
            IF lv_rows > 1.
              lv_len = strlen( lo_json->slice( |/tables/{ sy-index }/rows| )->stringify( ) ).
              IF lv_len > lv_big_len.
                lv_big = sy-index.
                lv_big_len = lv_len.
              ENDIF.
            ENDIF.
          ENDDO.
          IF lv_big = 0.
            EXIT.
          ENDIF.
          lv_table = |/tables/{ lv_big }|.
          lv_rows = lines( lo_json->members( |{ lv_table }/rows| ) ).
          lv_keep_rows = nmax( val1 = 1
                                     val2 = lv_rows DIV 2 ).
          WHILE lv_rows > lv_keep_rows.
            lo_json->delete( |{ lv_table }/rows/{ lv_rows }| ).
            lv_rows = lv_rows - 1.
          ENDWHILE.
          lo_json->set_boolean( iv_path = |{ lv_table }/truncated|
                                iv_val  = abap_true ).
          " one note per table, where it was first shortened, with the rows
          " it keeps in the end
          lv_short_id = lo_json->get_string( |{ lv_table }/id| ).
          READ TABLE lt_short ASSIGNING <short> WITH KEY id = lv_short_id. "#EC CI_SORTSEQ
          IF sy-subrc <> 0.
            CLEAR temp67.
            temp67-id = lv_short_id.
            APPEND temp67 TO lt_short ASSIGNING <short>.
          ENDIF.
          <short>-rows = lv_keep_rows.
        ENDWHILE.
        " max_rows has no offset - the later rows are reached by their path,
        " as the reference says
        LOOP AT lt_short INTO ls_short.
          temp68 = |table { ls_short-id } shows its first { ls_short-rows } row(s) to fit the answer - rowCount counts | &&
|them all, and app_act still reaches a cell of a later row as <table path or id>/<row>/<COLUMN>|.
          INSERT temp68
                 INTO TABLE lt_note.
        ENDLOOP.
        result = lo_json->stringify( ).
        IF strlen( result ) > c_answer_budget.
          INSERT `the snapshot is still larger than one answer should be` INTO TABLE lt_note.
        ENDIF.
        IF lt_note IS NOT INITIAL.
          note = |cut to fit one answer: { concat_lines_of( table = lt_note
                                                           sep   = `; ` ) }|.
        ENDIF.
      CATCH cx_root.
        " not a snapshot: as it is
        result = json.
        CLEAR note.
    ENDTRY.

  ENDMETHOD.

  METHOD tool_result.

    DATA temp69 TYPE string.
    DATA temp27 TYPE string.
    IF note IS NOT INITIAL.
      temp69 = |,\{"type":"text","text":{ z2ui5_cl_agent_viewxml=>json_string( note ) }\}|.
    ELSE.
      CLEAR temp69.
    ENDIF.
    IF is_error = abap_true.
      temp27 = `true`.
    ELSE.
      temp27 = `false`.
    ENDIF.
    result = |\{"content":[\{"type":"text","text":{ z2ui5_cl_agent_viewxml=>json_string( text ) }\}| &&
             |{ temp69 }]| &&
             |,"isError":{ temp27 }\}|.

  ENDMETHOD.

  METHOD rpc_result.

    rv_out = |\{"jsonrpc":"2.0","id":{ id },"result":{ result }\}|.

  ENDMETHOD.

  METHOD rpc_error.

    rv_out = |\{"jsonrpc":"2.0","id":{ id },"error":\{"code":{ code },"message":{ z2ui5_cl_agent_viewxml=>json_string( text ) }\}\}|.

  ENDMETHOD.

  METHOD get_tools.

    DATA lv_max_rows TYPE string.
    DATA lv_max_rows_kept TYPE string.
    DATA lv_max_rows_once TYPE string.
    lv_max_rows = `"max_rows":{"type":"number","description":"table rows per table in the snapshot (default 20, max 200)"}`.
    lv_max_rows_kept = `"max_rows":{"type":"number","description":"table rows per table, kept for the session's next ` &&
                             `answers (default: the last max_rows given)"}`.
    " app_describe reads, it changes no session: its max_rows is for its answer
    lv_max_rows_once = `"max_rows":{"type":"number","description":"table rows per table in this answer only ` &&
                             `(default: the last max_rows of app_start or app_act)"}`.

    result = `{"tools":[` &&
      `{"name":"app_list","description":"The abap2UI5 apps of this SAP system an agent may start with app_start: the classes ` &&
      `that implement ` && z2ui5_cl_agent_settings=>if_agent_app_name( ) && ` (source \"interface\") and the ones an administrator allowed (source \"setting\"), ` &&
      `each with the description the app gives itself. Optional filter: a substring of the class name. Starts nothing.",` &&
      `"inputSchema":{"type":"object","properties":{"filter":{"type":"string","description":"substring of the class name, ` &&
      `case-insensitive"}}}},` &&
      `{"name":"app_start","description":"Start an abap2UI5 app as your SAP user and get its screen as an AGENT SNAPSHOT (v1): ` &&
      `the fields you can fill (id, model path, label, kind, current value, editable, choice values), the actions you can fire ` &&
      `(event name and arguments of each button, link, row and value-help wire), the tables (columns, the first rows, ` &&
      `selection), the messages (toast, message box, MessageStrip, field value states, message popover items) and some static text - read from the ` &&
      `abap2UI5 protocol itself, no browser. Continue with app_act using the snapshot's session. Optional values are applied ` &&
      `as pending edits right after the start.",` &&
      `"inputSchema":{"type":"object","properties":{"app":{"type":"string","description":"the app class to start (app_list ` &&
      `names them)"},"values":{"type":"object","description":"optional { \"<field id, model path or name>\": value } kept as ` &&
      `pending edits (sent with the next app_act event)"},` && lv_max_rows && `},"required":["app"]}},` &&
      `{"name":"app_describe","description":"The current agent snapshot of a running app session - answered from what the ` &&
      `endpoint kept, no roundtrip. Pending edits (values sent without an event) show as the fields' values and are listed ` &&
      `under pending.",` &&
      `"inputSchema":{"type":"object","properties":{"session":{"type":"string","description":"the session of the last ` &&
      `snapshot"},` && lv_max_rows_once && `},"required":["session"]}},` &&
      `{"name":"app_act","description":"Operate a running app session: fill fields and fire one event, then get the next ` &&
      `agent snapshot. values { \"<field id | model path | name>\": value } (table cells as \"<table path or id>/<row>/<COLUMN>\", ` &&
      `e.g. \"/T_TAB/2/SELKZ\" to select a row) go out as the model delta of the roundtrip; event is an action's event name ` &&
      `or its id (\"a3\"); row (0-based) fills the row-dependent arguments of a row action (\"$row:FIELD\", ` &&
      `\"$source:text\", and the row-valued event parameters such as ${$parameters>/listItem}.getBindingContext()...); ` &&
      `on a SelectDialog/TableSelectDialog the confirm action is the pick: row selects that row as a click does (its ` &&
      `selectionField, sent as the model delta) and fills selectedItem/selectedContexts arguments from it; args ` &&
      `(positional, null = let the client fill it) supplies arguments the browser would compute. Without event the values stay pending, as typing ` &&
      `does in the browser. Strict: an event that is not among the snapshot's actions, a field that is not on the screen or ` &&
      `not editable, a choice outside its values is refused - the error names what is allowed - and nothing is sent. ` &&
      `Actions with policy \"confirm\" or \"forbidden\" are never fired by an agent; confirm answers with a URL that hands ` &&
      `the screen over to the user. \"@CLOSE_POPUP\" / \"@CLOSE_POPOVER\" close the dialog locally, as the browser does.",` &&
      `"inputSchema":{"type":"object","properties":{"session":{"type":"string","description":"the session of the last ` &&
      `snapshot"},"values":{"type":"object","description":"{ \"<field id, model path or name>\": value, \"<table path>/<row>/` &&
      `<COLUMN>\": value }"},"event":{"type":"string","description":"the action to fire: its event name (e.g. \"SAVE\") or ` &&
      `its id (\"a3\")"},"args":{"type":"array","description":"event arguments, positional to the action's args; null where ` &&
      `the client fills the value in"},"row":{"type":"number","description":"for a row action: the row index (0-based) in ` &&
      `its table - for a selection dialog's confirm, the row to pick"},` && lv_max_rows_kept && `},"required":["session"]}}` &&
      `]}`.

  ENDMETHOD.

ENDCLASS.
