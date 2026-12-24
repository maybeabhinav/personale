package com.abhinavgpt.server.dto;

import com.fasterxml.jackson.annotation.JsonUnwrapped;

public record CurrentWork(@JsonUnwrapped ClientActivity activity, ClientWork work) {}
