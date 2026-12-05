"! An OpenAI-compatible Chat Completions endpoint as a z2ui5_if_agent_llm -
"! OpenAI itself, or a server or gateway that speaks the same wire format:
"! a local Ollama, LM Studio, vLLM, LiteLLM, a SAP AI Core proxy. Raw HTTP,
"! one non-streaming request per chat call:
"!
"!   POST {url}     (default https://api.openai.com/v1/chat/completions)
"!   Authorization: Bearer {key}
"!   {"model":...,"max_completion_tokens":...,"messages":[{"role":"system",...},...]}
"!
"! It is not the default provider: enter Z2UI5_CL_AGENT_LLM_OPENAI as the
"! provider class in the agent settings (kind LLM, z2ui5_cl_agent_app_admin).
"! The settings decide:
"!   model        mandatory - there is no default, the id is the server's
"!   url          default https://api.openai.com/v1/chat/completions; with a
"!                destination the path below it (default /v1/chat/completions)
"!   destination  ABAP Standard: an SM59 destination (type G); ABAP Cloud:
"!                a communication arrangement SCENARIO/SERVICE_ID
"!   key          sent as Authorization: Bearer (empty: the destination or a
"!                gateway authenticates - a local Ollama needs none)
"!   timeout      seconds, default 300
"!
"! The system prompt travels as the first message with the role system -
"! this API has no field of its own for it. A structured answer is asked
"! for with response_format json_schema. The effort of a request is not
"! sent: only some models of some servers take reasoning_effort, and the
"! others answer it with a 400. fallback and beta are settings of the
"! Claude provider and mean nothing here. An endpoint that wants the key in
"! another header (Azure OpenAI: api-key) is reached through a destination
"! or a gateway that adds it.
"!
"! finish_reason is answered in the vocabulary of z2ui5_if_agent_llm=&gt;cs_stop:
"! stop is end_turn, length is max_tokens, content_filter and a message
"! that carries a refusal are refusal - the wrapper turns the last three
"! into z2ui5_cx_agent_llm. Anything else passes as it came.
CLASS z2ui5_cl_agent_llm_openai DEFINITION PUBLIC FINAL CREATE PUBLIC.

  PUBLIC SECTION.

    INTERFACES z2ui5_if_agent_llm.

    CONSTANTS c_default_url TYPE string VALUE `https://api.openai.com/v1/chat/completions`.
    CONSTANTS c_default_path TYPE string VALUE `/v1/chat/completions`.
    CONSTANTS c_default_timeout TYPE i VALUE 300.
    "! The name a structured answer's schema is sent under - the API wants one.
    CONSTANTS c_schema_name TYPE string VALUE `answer`.

    "! The JSON body of a request - public for the unit tests.
    METHODS build_body
      IMPORTING
        is_request    TYPE z2ui5_if_agent_llm=>ty_s_request
      RETURNING
        VALUE(result) TYPE string
      RAISING
        z2ui5_cx_agent_llm.

    "! The HTTP request of a chat call - public for the unit tests.
    METHODS build_request
      IMPORTING
        is_request    TYPE z2ui5_if_agent_llm=>ty_s_request
      RETURNING
        VALUE(result) TYPE z2ui5_if_agent_llm_http=>ty_s_request
      RAISING
        z2ui5_cx_agent_llm.

    "! An HTTP answer as a chat answer, or the exception it stands for.
    CLASS-METHODS parse_response
      IMPORTING
        is_response   TYPE z2ui5_if_agent_llm_http=>ty_s_response
      RETURNING
        VALUE(result) TYPE z2ui5_if_agent_llm=>ty_s_response
      RAISING
        z2ui5_cx_agent_llm.

  PROTECTED SECTION.

  PRIVATE SECTION.

    CLASS-METHODS setting
      IMPORTING
        item          TYPE string
        default_value TYPE string OPTIONAL
      RETURNING
        VALUE(result) TYPE string.

    CLASS-METHODS map_stop_reason
      IMPORTING
        val           TYPE string
      RETURNING
        VALUE(result) TYPE string.

    "! The text of an error answer: {"error":{"message":...}} (OpenAI),
    "! {"error":"..."} (Ollama), else the start of the body.
    CLASS-METHODS error_text
      IMPORTING
        io_json       TYPE REF TO z2ui5_if_agent_ajs
        body          TYPE string
      RETURNING
        VALUE(result) TYPE string.

ENDCLASS.


CLASS z2ui5_cl_agent_llm_openai IMPLEMENTATION.

  METHOD setting.

    result = condense( z2ui5_cl_agent_settings=>get_llm( item ) ).
    IF result IS INITIAL.
      result = default_value.
    ENDIF.

  ENDMETHOD.

  METHOD map_stop_reason.

    CASE val.
      WHEN `stop`.
        result = z2ui5_if_agent_llm=>cs_stop-end_turn.
      WHEN `length`.
        result = z2ui5_if_agent_llm=>cs_stop-max_tokens.
      WHEN `content_filter`.
        result = z2ui5_if_agent_llm=>cs_stop-refusal.
      WHEN OTHERS.
        result = val.
    ENDCASE.

  ENDMETHOD.

  METHOD error_text.

    IF io_json IS BOUND.
      TRY.
          result = io_json->get_string( `/error/message` ).
          IF result IS INITIAL.
            result = io_json->get_string( `/error` ).
          ENDIF.
        CATCH cx_root.
          CLEAR result.
      ENDTRY.
    ENDIF.
    IF result IS INITIAL.
      result = z2ui5_cl_agent_viewxml=>cut( val = body
                                            len = 200 ).
    ENDIF.

  ENDMETHOD.

  METHOD build_body.

    DATA lt_message TYPE string_table.

    DATA lv_model TYPE string.
      DATA temp10 LIKE LINE OF lt_message.
    DATA ls_message LIKE LINE OF is_request-t_message.
      DATA temp11 LIKE LINE OF lt_message.
    DATA temp12 TYPE i.
          DATA lx TYPE REF TO cx_root.
    lv_model = setting( z2ui5_cl_agent_settings=>cs_llm-model ).
    IF lv_model IS INITIAL.
      RAISE EXCEPTION TYPE z2ui5_cx_agent_llm
        EXPORTING
          kind = z2ui5_cx_agent_llm=>cs_kind-config
          text = |the OpenAI-compatible provider has no model - an agent administrator enters one | &&
                 |in the agent settings ({ z2ui5_cl_agent_settings=>get_admin_app( ) }, "Language model")|.
    ENDIF.
    IF is_request-t_message IS INITIAL.
      RAISE EXCEPTION TYPE z2ui5_cx_agent_llm
        EXPORTING
          kind = z2ui5_cx_agent_llm=>cs_kind-config
          text = `a chat call needs at least one message`.
    ENDIF.

    " the system prompt is the first message - this API has no field for it
    IF is_request-system IS NOT INITIAL.
      temp10 = |\{"role":"system","content":{ z2ui5_cl_agent_viewxml=>json_string( is_request-system ) }\}|.
      INSERT temp10 INTO TABLE lt_message.
    ENDIF.
    LOOP AT is_request-t_message INTO ls_message.
      temp11 = |\{"role":{ z2ui5_cl_agent_viewxml=>json_string( ls_message-role ) }| &&
|,"content":{ z2ui5_cl_agent_viewxml=>json_string( ls_message-content ) }\}|.
      INSERT temp11 INTO TABLE lt_message.
    ENDLOOP.

    IF is_request-max_tokens > 0.
      temp12 = is_request-max_tokens.
    ELSE.
      temp12 = z2ui5_cl_agent_llm=>c_default_max_tokens.
    ENDIF.
    result = |\{"model":{ z2ui5_cl_agent_viewxml=>json_string( lv_model ) }| &&
             |,"max_completion_tokens":{ temp12 }| &&
             |,"messages":[{ concat_lines_of( table = lt_message
                                              sep   = `,` ) }]|.
    IF is_request-schema IS NOT INITIAL.
      " the schema is embedded as JSON - checked first, so a broken schema
      " is a readable error here and not a 400 from the service
      TRY.
          z2ui5_cl_agent_ajs=>parse( is_request-schema ).
        CATCH cx_root INTO lx.
          RAISE EXCEPTION TYPE z2ui5_cx_agent_llm
            EXPORTING
              kind     = z2ui5_cx_agent_llm=>cs_kind-config
              text     = `the JSON schema of the request is no valid JSON`
              previous = lx.
      ENDTRY.
      result = |{ result },"response_format":\{"type":"json_schema","json_schema":| &&
               |\{"name":"{ c_schema_name }","schema":{ is_request-schema }\}\}|.
    ENDIF.
    result = |{ result }\}|.

  ENDMETHOD.

  METHOD build_request.
    DATA temp13 TYPE string.
    DATA temp14 TYPE z2ui5_if_agent_llm_http=>ty_s_header.
    DATA lv_key TYPE string.
      DATA temp15 TYPE z2ui5_if_agent_llm_http=>ty_s_header.

    result-body = build_body( is_request ).
    result-destination = setting( z2ui5_cl_agent_settings=>cs_llm-destination ).
    IF result-destination IS INITIAL.
      temp13 = c_default_url.
    ELSE.
      temp13 = c_default_path.
    ENDIF.
    result-url = setting( item          = z2ui5_cl_agent_settings=>cs_llm-url
                          default_value = temp13 ).
    TRY.
        result-timeout = setting( item          = z2ui5_cl_agent_settings=>cs_llm-timeout
                                  default_value = |{ c_default_timeout }| ).
      CATCH cx_root.
        result-timeout = c_default_timeout.
    ENDTRY.
    IF result-timeout <= 0.
      result-timeout = c_default_timeout.
    ENDIF.

    CLEAR temp14.
    temp14-name = `content-type`.
    temp14-value = `application/json`.
    INSERT temp14 INTO TABLE result-t_header.
    lv_key = z2ui5_cl_agent_settings=>get_llm_key( ).
    IF lv_key IS NOT INITIAL.
      CLEAR temp15.
      temp15-name = `Authorization`.
      temp15-value = |Bearer { lv_key }|.
      INSERT temp15 INTO TABLE result-t_header.
    ENDIF.

  ENDMETHOD.

  METHOD parse_response.

    DATA lo_json TYPE REF TO z2ui5_if_agent_ajs.
      DATA temp1 TYPE xsdboolean.
        DATA lx TYPE REF TO cx_root.

    TRY.
        lo_json = z2ui5_cl_agent_ajs=>parse( is_response-body ).
      CATCH cx_root.
        CLEAR lo_json.
    ENDTRY.

    IF is_response-status <> 200.
      temp1 = boolc( is_response-status = 408 OR is_response-status = 429 OR is_response-status >= 500 ).
      RAISE EXCEPTION TYPE z2ui5_cx_agent_llm
        EXPORTING
          kind        = z2ui5_cx_agent_llm=>cs_kind-http
          text        = |the Chat Completions endpoint answered HTTP { is_response-status } { is_response-reason } - | &&
                        error_text( io_json = lo_json
                                    body    = is_response-body )
          http_status = is_response-status
          retryable   = temp1.
    ENDIF.

    IF lo_json IS NOT BOUND.
      RAISE EXCEPTION TYPE z2ui5_cx_agent_llm
        EXPORTING
          kind        = z2ui5_cx_agent_llm=>cs_kind-response
          text        = `the Chat Completions endpoint answered with no JSON`
          http_status = is_response-status.
    ENDIF.

    TRY.
        result-id = lo_json->get_string( `/id` ).
        result-model = lo_json->get_string( `/model` ).
        result-stop_reason = map_stop_reason( lo_json->get_string( `/choices/1/finish_reason` ) ).
        result-usage-input_tokens = lo_json->get_integer( `/usage/prompt_tokens` ).
        result-usage-output_tokens = lo_json->get_integer( `/usage/completion_tokens` ).
        result-usage-cache_read = lo_json->get_integer( `/usage/prompt_tokens_details/cached_tokens` ).
        result-text = lo_json->get_string( `/choices/1/message/content` ).
        " a declined request: content is null, message.refusal says why and
        " finish_reason is stop - answered as a refusal, which the wrapper
        " refuses
        IF result-text IS INITIAL AND lo_json->get_string( `/choices/1/message/refusal` ) IS NOT INITIAL.
          result-stop_reason = z2ui5_if_agent_llm=>cs_stop-refusal.
        ENDIF.
      CATCH cx_root INTO lx.
        RAISE EXCEPTION TYPE z2ui5_cx_agent_llm
          EXPORTING
            kind     = z2ui5_cx_agent_llm=>cs_kind-response
            text     = `the answer of the Chat Completions endpoint is not a chat completion`
            previous = lx.
    ENDTRY.

    " a 200 that carries an error object (some gateways) or no choice at all
    IF result-stop_reason IS INITIAL AND result-text IS INITIAL.
      RAISE EXCEPTION TYPE z2ui5_cx_agent_llm
        EXPORTING
          kind        = z2ui5_cx_agent_llm=>cs_kind-response
          text        = |the Chat Completions endpoint answered without a choice - | &&
                        error_text( io_json = lo_json
                                    body    = is_response-body )
          http_status = is_response-status.
    ENDIF.

  ENDMETHOD.

  METHOD z2ui5_if_agent_llm~chat.

    DATA ls_http TYPE z2ui5_if_agent_llm_http=>ty_s_request.
    DATA ls_response TYPE z2ui5_if_agent_llm_http=>ty_s_response.
    ls_http = build_request( is_request ).
    ls_response = z2ui5_cl_agent_llm=>get_http( )->post( ls_http ).
    result = parse_response( ls_response ).

  ENDMETHOD.

ENDCLASS.
