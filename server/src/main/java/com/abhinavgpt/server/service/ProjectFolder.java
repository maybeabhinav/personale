package com.abhinavgpt.server.service;

import java.util.Arrays;
import java.util.List;
import java.util.Objects;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Where a terminal or editor window works. The root is the folder of the repository, or else the folder itself. */
record ProjectFolder(String repository, String root, String path) {

    private static final Pattern CONTEXT = Pattern.compile("(?:(.+): )?([~/].*)");
    /** Folders with these names, or with the name of the user, hold the work for all clients. */
    private static final Set<String> COMMON = Set.of("~", "", "home", "users", "user", "documents", "desktop", "code", "dev", "git", "repos", "projects",
        "src", "source", "work", "workspace", "workspaces", "worktrees", "apps", "clients", "sites", ClientMatcher.fold(System.getProperty("user.name", "")));

    /** Null when the context of a window is not a folder. The tracker sends the name of a repository only once in its path. */
    static ProjectFolder of(String context) {
        Matcher found = context == null ? null : CONTEXT.matcher(context);
        if (found == null || !found.matches()) return null;
        String path = found.group(2);
        if (found.group(1) == null) return new ProjectFolder(null, path, path);
        List<String> parts = List.of(path.split("/"));
        int name = parts.lastIndexOf(found.group(1));
        return new ProjectFolder(found.group(1), name < 0 ? path : String.join("/", parts.subList(0, name + 1)), path);
    }

    /** The keyword is a word of the name of the project, or the end of its path. */
    boolean isNamed(String keyword) {
        if (keyword.contains("/")) return ("/" + ClientMatcher.fold(root) + "/").endsWith(asPart(keyword));
        return (repository != null || !COMMON.contains(name())) && ClientMatcher.containsWord(name(), keyword);
    }

    String name() {
        return ClientMatcher.fold(repository != null ? repository : root.substring(root.lastIndexOf('/') + 1));
    }

    /** The name is the end of the path of the project. */
    boolean isAt(String name) {
        return ("/" + ClientMatcher.fold(root)).endsWith("/" + name);
    }

    static boolean isCommon(String name) {
        return COMMON.contains(name.substring(name.lastIndexOf('/') + 1));
    }

    /** The keyword is a word of any folder of the path, or a part of the path. */
    boolean isInside(String keyword) {
        String folded = ClientMatcher.fold(path);
        if (keyword.contains("/")) return ("/" + folded + "/").contains(asPart(keyword));
        return Arrays.stream(folded.split("/")).anyMatch(part -> !COMMON.contains(part) && ClientMatcher.containsWord(part, keyword));
    }

    private static String asPart(String keyword) {
        return "/" + keyword + (keyword.endsWith("/") ? "" : "/");
    }

    boolean matches(String keyword) {
        return isNamed(keyword) || isInside(keyword);
    }

    static String rootOf(ProjectFolder folder) {
        return folder == null ? null : folder.root();
    }

    static boolean isSame(ProjectFolder a, ProjectFolder b) {
        return Objects.equals(rootOf(a), rootOf(b));
    }
}
