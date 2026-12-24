package com.abhinavgpt.server.dto;

import java.util.List;

/** Which rule wins for a text. `as` says how it was read: title, folder or address. `others` match too, but lose. */
public record RuleTest(String as, String client, String project, CurrentWork.Reason reason, String why,
                       List<Evidence.Choice> choices, List<Evidence.Choice> others) {}
