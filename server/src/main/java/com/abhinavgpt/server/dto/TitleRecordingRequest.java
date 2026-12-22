package com.abhinavgpt.server.dto;

public record TitleRecordingRequest(Kind kind, String name, Boolean enabled) {
    public enum Kind { app, website }
}
