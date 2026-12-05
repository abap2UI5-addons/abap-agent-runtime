"! The OpenAI-compatible provider against a transport double: the request
"! it sends (headers, body) and how it reads answers and errors - no
"! request leaves the test.
CLASS ltd_http DEFINITION FINAL FOR TESTING.

  PUBLIC SECTION.

    INTERFACES z2ui5_if_agent_llm_http.

    DATA ms_sent TYPE z2ui5_if_agent_llm_http=>ty_s_request.
    DATA ms_answer TYPE z2ui5_if_agent_llm_http=>ty_s_response.

ENDCLASS.


CLASS ltd_http IMPLEMENTATION.

  METHOD z2ui5_if_agent_llm_http~post.

    ms_sent = is_request.
    result = ms_answer.

  ENDMETHOD.

ENDCLASS.


CLASS ltcl_openai DEFINITION FINAL FOR TESTING DURATION SHORT RISK LEVEL DANGEROUS.

  PRIVATE SECTION.

    DATA mo_http TYPE REF TO ltd_http.

    METHODS setup.
    METHODS teardown.

    METHODS request_shape FOR TESTING RAISING cx_static_check.
    METHODS settings_apply FOR TESTING RAISING cx_static_check.
    METHODS model_is_mandatory FOR TESTING RAISING cx_static_check.
    METHODS answer_read FOR TESTING RAISING cx_static_check.
    METHODS through_the_wrapper FOR TESTING RAISING cx_static_check.
    METHODS refusal_through_wrapper FOR TESTING RAISING cx_static_check.
    METHODS cut_off_through_wrapper FOR TESTING RAISING cx_static_check.
    METHODS rate_limit_retryable FOR TESTING RAISING cx_static_check.
    METHODS error_as_text FOR TESTING RAISING cx_static_check.
    METHODS no_choice_is_no_answer FOR TESTING RAISING cx_static_check.

    METHODS header
      IMPORTING
        name          TYPE string
      RETURNING
        VALUE(result) TYPE string.

    CLASS-METHODS request
      RETURNING
        VALUE(result) TYPE z2ui5_if_agent_llm=>ty_s_request.

ENDCLASS.


CLASS ltcl_openai IMPLEMENTATION.

  METHOD setup.

    " the settings live in the test buffer - the system's Z2UI5_T_17 (its
    " API key too) is neither changed nor committed by the demos' COMMIT
    z2ui5_cl_agent_settings=>set_test_buffer( ).
    " a placeholder, never a real key - the transport is a double
    z2ui5_cl_agent_settings=>set_llm( item  = z2ui5_cl_agent_settings=>cs_llm-key
                                      value = `test-key` ).
    z2ui5_cl_agent_settings=>set_llm( item  = z2ui5_cl_agent_settings=>cs_llm-model
                                      value = `test-model` ).
    CREATE OBJECT mo_http.
    CLEAR mo_http->ms_answer.
    mo_http->ms_answer-status = 200.
    mo_http->ms_answer-body = `{"id":"chatcmpl-1","object":"chat.completion","model":"test-model-2026",` &&
`"choices":[{"index":0,"message":{"role":"assistant","content":"{\"a\":\"b\"}","refusal":null},` &&
`"finish_reason":"stop"}],` &&
`"usage":{"prompt_tokens":120,"completion_tokens":30,"prompt_tokens_details":{"cached_tokens":100}}}`.
    z2ui5_cl_agent_llm=>set_http( mo_http ).

  ENDMETHOD.

  METHOD teardown.

    z2ui5_cl_agent_llm=>set_http( ).
    z2ui5_cl_agent_settings=>end_test_buffer( ).

  ENDMETHOD.

  METHOD request.
    DATA temp1 TYPE z2ui5_if_agent_llm=>ty_t_message.
    DATA temp2 LIKE LINE OF temp1.

    CLEAR result.
    result-purpose = `test`.
    result-system = `You answer in JSON.`.
    result-schema = `{"type":"object","additionalProperties":false,"required":["a"],"properties":{"a":{"type":"string"}}}`.
    result-effort = `low`.
    result-max_tokens = 16000.
    CLEAR temp1.
    temp2-role = `user`.
    temp2-content = `say "b"`.
    INSERT temp2 INTO TABLE temp1.
    result-t_message = temp1.

  ENDMETHOD.

  METHOD header.

    DATA ls_header TYPE z2ui5_if_agent_llm_http=>ty_s_header.
    READ TABLE mo_http->ms_sent-t_header INTO ls_header WITH KEY name = name. "#EC CI_SORTSEQ
    IF sy-subrc = 0.
      result = ls_header-value.
    ENDIF.

  ENDMETHOD.

  METHOD request_shape.

    DATA temp1 TYPE REF TO z2ui5_cl_agent_llm_openai.
    DATA ls_sent LIKE mo_http->ms_sent.
    CREATE OBJECT temp1 TYPE z2ui5_cl_agent_llm_openai.
    temp1->z2ui5_if_agent_llm~chat( request( ) ).

    ls_sent = mo_http->ms_sent.
    cl_abap_unit_assert=>assert_equals( act = ls_sent-url
                                        exp = `https://api.openai.com/v1/chat/completions` ).
    cl_abap_unit_assert=>assert_equals( act = header( `Authorization` )
                                        exp = `Bearer test-key` ).
    cl_abap_unit_assert=>assert_equals( act = header( `content-type` )
                                        exp = `application/json` ).
    cl_abap_unit_assert=>assert_equals( act = ls_sent-timeout
                                        exp = 300 ).
    " the system prompt is the first message; the effort is not sent
    cl_abap_unit_assert=>assert_equals(
        act = ls_sent-body
        exp = `{"model":"test-model","max_completion_tokens":16000,` &&
              `"messages":[{"role":"system","content":"You answer in JSON."},{"role":"user","content":"say \"b\""}],` &&
              `"response_format":{"type":"json_schema","json_schema":{"name":"answer","schema":` &&
              `{"type":"object","additionalProperties":false,"required":["a"],"properties":{"a":{"type":"string"}}}}}}` ).

  ENDMETHOD.

  METHOD settings_apply.
    DATA ls_request TYPE z2ui5_if_agent_llm=>ty_s_request.
    DATA temp2 TYPE REF TO z2ui5_cl_agent_llm_openai.
    DATA ls_sent LIKE mo_http->ms_sent.

    z2ui5_cl_agent_settings=>set_llm( item  = z2ui5_cl_agent_settings=>cs_llm-destination
                                      value = `MY_GATEWAY` ).
    z2ui5_cl_agent_settings=>set_llm( item  = z2ui5_cl_agent_settings=>cs_llm-timeout
                                      value = `30` ).
    z2ui5_cl_agent_settings=>set_llm( z2ui5_cl_agent_settings=>cs_llm-key ).
    ls_request = request( ).
    CLEAR ls_request-schema.
    CLEAR ls_request-system.
    CREATE OBJECT temp2 TYPE z2ui5_cl_agent_llm_openai.
    temp2->z2ui5_if_agent_llm~chat( ls_request ).

    ls_sent = mo_http->ms_sent.
    cl_abap_unit_assert=>assert_equals( act = ls_sent-destination
                                        exp = `MY_GATEWAY` ).
    cl_abap_unit_assert=>assert_equals( act = ls_sent-url
                                        exp = `/v1/chat/completions` ).
    cl_abap_unit_assert=>assert_equals( act = ls_sent-timeout
                                        exp = 30 ).
    " no key: the destination authenticates
    cl_abap_unit_assert=>assert_initial( header( `Authorization` ) ).
    cl_abap_unit_assert=>assert_equals(
        act = ls_sent-body
        exp = `{"model":"test-model","max_completion_tokens":16000,"messages":[{"role":"user","content":"say \"b\""}]}` ).

  ENDMETHOD.

  METHOD model_is_mandatory.
        DATA temp3 TYPE REF TO z2ui5_cl_agent_llm_openai.
        DATA lx TYPE REF TO z2ui5_cx_agent_llm.

    z2ui5_cl_agent_settings=>set_llm( z2ui5_cl_agent_settings=>cs_llm-model ).
    TRY.
        CREATE OBJECT temp3 TYPE z2ui5_cl_agent_llm_openai.
        temp3->z2ui5_if_agent_llm~chat( request( ) ).
        cl_abap_unit_assert=>fail( `no model must raise` ).
      CATCH z2ui5_cx_agent_llm INTO lx.
        cl_abap_unit_assert=>assert_equals( act = lx->kind
                                            exp = z2ui5_cx_agent_llm=>cs_kind-config ).
    ENDTRY.
    " nothing was sent
    cl_abap_unit_assert=>assert_initial( mo_http->ms_sent-body ).

  ENDMETHOD.

  METHOD answer_read.

    DATA ls_answer TYPE z2ui5_if_agent_llm=>ty_s_response.
    DATA temp3 TYPE REF TO z2ui5_cl_agent_llm_openai.
    CREATE OBJECT temp3 TYPE z2ui5_cl_agent_llm_openai.
    ls_answer = temp3->z2ui5_if_agent_llm~chat( request( ) ).

    cl_abap_unit_assert=>assert_equals( act = ls_answer-text
                                        exp = `{"a":"b"}` ).
    cl_abap_unit_assert=>assert_equals( act = ls_answer-stop_reason
                                        exp = `end_turn` ).
    cl_abap_unit_assert=>assert_equals( act = ls_answer-id
                                        exp = `chatcmpl-1` ).
    cl_abap_unit_assert=>assert_equals( act = ls_answer-model
                                        exp = `test-model-2026` ).
    cl_abap_unit_assert=>assert_equals( act = ls_answer-usage-input_tokens
                                        exp = 120 ).
    cl_abap_unit_assert=>assert_equals( act = ls_answer-usage-output_tokens
                                        exp = 30 ).
    cl_abap_unit_assert=>assert_equals( act = ls_answer-usage-cache_read
                                        exp = 100 ).

  ENDMETHOD.

  METHOD through_the_wrapper.

    " as an installation uses it: named as the provider class, created and
    " wrapped by z2ui5_cl_agent_llm, the structured answer parsed
    DATA lo_provider TYPE REF TO z2ui5_cl_agent_llm_openai.
    DATA ls_answer TYPE z2ui5_if_agent_llm=>ty_s_response.
    z2ui5_cl_agent_settings=>set_llm( item  = z2ui5_cl_agent_settings=>cs_llm-provider
                                      value = z2ui5_cl_ui5_util_context=>rtti_get_ref_type_name( lo_provider ) ).

    ls_answer = z2ui5_cl_agent_llm=>create( )->chat( request( ) ).

    cl_abap_unit_assert=>assert_bound( ls_answer-json ).
    cl_abap_unit_assert=>assert_equals( act = ls_answer-json->get_string( `/a` )
                                        exp = `b` ).
    cl_abap_unit_assert=>assert_char_cp( act = mo_http->ms_sent-body
                                         exp = `{"model":"test-model",*` ).

  ENDMETHOD.

  METHOD refusal_through_wrapper.

    DATA lo_provider TYPE REF TO z2ui5_cl_agent_llm_openai.
    DATA ls_answer TYPE z2ui5_if_agent_llm=>ty_s_response.
        DATA lx TYPE REF TO z2ui5_cx_agent_llm.

    " content null, the reason in message.refusal, finish_reason stop
    mo_http->ms_answer-body = `{"id":"chatcmpl-2","model":"test-model","choices":[{"index":0,` &&
                              `"message":{"role":"assistant","content":null,"refusal":"I cannot help with that."},` &&
                              `"finish_reason":"stop"}],"usage":{"prompt_tokens":5,"completion_tokens":0}}`.
    ls_answer = z2ui5_cl_agent_llm_openai=>parse_response( mo_http->ms_answer ).
    cl_abap_unit_assert=>assert_equals( act = ls_answer-stop_reason
                                        exp = z2ui5_if_agent_llm=>cs_stop-refusal ).

    z2ui5_cl_agent_settings=>set_llm( item  = z2ui5_cl_agent_settings=>cs_llm-provider
                                      value = z2ui5_cl_ui5_util_context=>rtti_get_ref_type_name( lo_provider ) ).
    TRY.
        z2ui5_cl_agent_llm=>create( )->chat( request( ) ).
        cl_abap_unit_assert=>fail( `a refusal is never an answer` ).
      CATCH z2ui5_cx_agent_llm INTO lx.
        cl_abap_unit_assert=>assert_equals( act = lx->kind
                                            exp = z2ui5_cx_agent_llm=>cs_kind-refusal ).
    ENDTRY.

    " a content filter is a refusal too
    mo_http->ms_answer-body = `{"id":"chatcmpl-3","model":"test-model","choices":[{"index":0,` &&
                              `"message":{"role":"assistant","content":""},"finish_reason":"content_filter"}]}`.
    ls_answer = z2ui5_cl_agent_llm_openai=>parse_response( mo_http->ms_answer ).
    cl_abap_unit_assert=>assert_equals( act = ls_answer-stop_reason
                                        exp = z2ui5_if_agent_llm=>cs_stop-refusal ).

  ENDMETHOD.

  METHOD cut_off_through_wrapper.

    DATA lo_provider TYPE REF TO z2ui5_cl_agent_llm_openai.
        DATA lx TYPE REF TO z2ui5_cx_agent_llm.
    z2ui5_cl_agent_settings=>set_llm( item  = z2ui5_cl_agent_settings=>cs_llm-provider
                                      value = z2ui5_cl_ui5_util_context=>rtti_get_ref_type_name( lo_provider ) ).
    mo_http->ms_answer-body = `{"id":"chatcmpl-4","model":"test-model","choices":[{"index":0,` &&
                              `"message":{"role":"assistant","content":"{\"a\":"},"finish_reason":"length"}]}`.
    TRY.
        z2ui5_cl_agent_llm=>create( )->chat( request( ) ).
        cl_abap_unit_assert=>fail( `a cut-off answer is never parsed` ).
      CATCH z2ui5_cx_agent_llm INTO lx.
        cl_abap_unit_assert=>assert_equals( act = lx->kind
                                            exp = z2ui5_cx_agent_llm=>cs_kind-max_tokens ).
    ENDTRY.

  ENDMETHOD.

  METHOD rate_limit_retryable.
        DATA temp4 TYPE REF TO z2ui5_cl_agent_llm_openai.
        DATA lx TYPE REF TO z2ui5_cx_agent_llm.
        DATA temp5 TYPE REF TO z2ui5_cl_agent_llm_openai.

    CLEAR mo_http->ms_answer.
    mo_http->ms_answer-status = 429.
    mo_http->ms_answer-reason = `Too Many Requests`.
    mo_http->ms_answer-body = `{"error":{"message":"slow down","type":"rate_limit_error"}}`.
    TRY.
        CREATE OBJECT temp4 TYPE z2ui5_cl_agent_llm_openai.
        temp4->z2ui5_if_agent_llm~chat( request( ) ).
        cl_abap_unit_assert=>fail( `429 must raise` ).
      CATCH z2ui5_cx_agent_llm INTO lx.
        cl_abap_unit_assert=>assert_equals( act = lx->http_status
                                            exp = 429 ).
        cl_abap_unit_assert=>assert_true( lx->retryable ).
        cl_abap_unit_assert=>assert_char_cp( act = lx->get_text( )
                                             exp = `*HTTP 429*slow down*` ).
    ENDTRY.

    CLEAR mo_http->ms_answer.
    mo_http->ms_answer-status = 400.
    mo_http->ms_answer-body = `{"error":{"message":"bad schema","type":"invalid_request_error"}}`.
    TRY.
        CREATE OBJECT temp5 TYPE z2ui5_cl_agent_llm_openai.
        temp5->z2ui5_if_agent_llm~chat( request( ) ).
        cl_abap_unit_assert=>fail( `400 must raise` ).
      CATCH z2ui5_cx_agent_llm INTO lx.
        cl_abap_unit_assert=>assert_false( lx->retryable ).
        cl_abap_unit_assert=>assert_equals( act = lx->kind
                                            exp = z2ui5_cx_agent_llm=>cs_kind-http ).
    ENDTRY.

  ENDMETHOD.

  METHOD error_as_text.
        DATA temp6 TYPE REF TO z2ui5_cl_agent_llm_openai.
        DATA lx TYPE REF TO z2ui5_cx_agent_llm.
        DATA temp7 TYPE REF TO z2ui5_cl_agent_llm_openai.

    " Ollama: the error is a plain string
    CLEAR mo_http->ms_answer.
    mo_http->ms_answer-status = 404.
    mo_http->ms_answer-body = `{"error":"model 'nope' not found"}`.
    TRY.
        CREATE OBJECT temp6 TYPE z2ui5_cl_agent_llm_openai.
        temp6->z2ui5_if_agent_llm~chat( request( ) ).
        cl_abap_unit_assert=>fail( `404 must raise` ).
      CATCH z2ui5_cx_agent_llm INTO lx.
        cl_abap_unit_assert=>assert_char_cp( act = lx->get_text( )
                                             exp = `*HTTP 404*model 'nope' not found*` ).
    ENDTRY.

    " a proxy's page: no JSON at all - the start of the body
    CLEAR mo_http->ms_answer.
    mo_http->ms_answer-status = 502.
    mo_http->ms_answer-body = `<html>Bad Gateway</html>`.
    TRY.
        CREATE OBJECT temp7 TYPE z2ui5_cl_agent_llm_openai.
        temp7->z2ui5_if_agent_llm~chat( request( ) ).
        cl_abap_unit_assert=>fail( `502 must raise` ).
      CATCH z2ui5_cx_agent_llm INTO lx.
        cl_abap_unit_assert=>assert_true( lx->retryable ).
        cl_abap_unit_assert=>assert_char_cp( act = lx->get_text( )
                                             exp = `*HTTP 502*Bad Gateway*` ).
    ENDTRY.

  ENDMETHOD.

  METHOD no_choice_is_no_answer.
        DATA temp8 TYPE REF TO z2ui5_cl_agent_llm_openai.
        DATA lx TYPE REF TO z2ui5_cx_agent_llm.
        DATA temp9 TYPE REF TO z2ui5_cl_agent_llm_openai.

    mo_http->ms_answer-body = `{"error":{"message":"upstream unavailable"}}`.
    TRY.
        CREATE OBJECT temp8 TYPE z2ui5_cl_agent_llm_openai.
        temp8->z2ui5_if_agent_llm~chat( request( ) ).
        cl_abap_unit_assert=>fail( `a 200 without a choice must raise` ).
      CATCH z2ui5_cx_agent_llm INTO lx.
        cl_abap_unit_assert=>assert_equals( act = lx->kind
                                            exp = z2ui5_cx_agent_llm=>cs_kind-response ).
        cl_abap_unit_assert=>assert_char_cp( act = lx->get_text( )
                                             exp = `*upstream unavailable*` ).
    ENDTRY.

    mo_http->ms_answer-body = `not json`.
    TRY.
        CREATE OBJECT temp9 TYPE z2ui5_cl_agent_llm_openai.
        temp9->z2ui5_if_agent_llm~chat( request( ) ).
        cl_abap_unit_assert=>fail( `no JSON must raise` ).
      CATCH z2ui5_cx_agent_llm INTO lx.
        cl_abap_unit_assert=>assert_equals( act = lx->kind
                                            exp = z2ui5_cx_agent_llm=>cs_kind-response ).
    ENDTRY.

  ENDMETHOD.

ENDCLASS.
