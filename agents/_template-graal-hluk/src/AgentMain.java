public class AgentMain {
    public static void main(String[] args) {
        String id = System.getenv("NANOVM_AGENT_ID");
        if (id == null || id.isBlank()) {
            id = "unknown";
        }
        System.out.println("nanovm graal-native agent=" + id);
        String key = System.getenv("OPENAI_API_KEY");
        System.out.println("OPENAI_API_KEY set=" + (key != null && !key.isBlank()));
        System.out.println("NANOVM_ROOT=" + System.getenv("NANOVM_ROOT"));
    }
}
