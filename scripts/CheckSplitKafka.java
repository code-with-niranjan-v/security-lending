import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.util.Arrays;
import java.util.List;
import java.util.Map;
import java.util.concurrent.TimeUnit;
import org.apache.kafka.clients.admin.Admin;

class CheckSplitKafka {
    private static final List<String> TOPICS = List.of(
        "borrower.commands.v1", "borrower.confirmations.v1", "borrower.events.v1",
        "lender.commands.v1", "lender.confirmations.v1", "lender.events.v1",
        "lender.lifecycle.commands.v1", "lender.lifecycle.events.v1"
    );

    public static void main(String[] args) {
        String bootstrap = args[0];
        boolean split = Boolean.parseBoolean(args[1]);
        var requiredTopics = args.length > 2 ? Arrays.asList(args).subList(2, args.length) : TOPICS;
        try (var admin = Admin.create(Map.of(
            "bootstrap.servers", bootstrap,
            "request.timeout.ms", "3000",
            "default.api.timeout.ms", "6000"
        ))) {
            var brokers = admin.describeCluster().nodes().get(7, TimeUnit.SECONDS);
            if (brokers.isEmpty()) {
                throw new IllegalStateException("The cluster returned no brokers.");
            }
            for (var broker : brokers) {
                for (var address : InetAddress.getAllByName(broker.host())) {
                    if (address.isAnyLocalAddress() || (split && address.isLoopbackAddress())) {
                        throw new IllegalStateException(
                            "Broker advertises " + broker.host() + ":" + broker.port()
                            + ". Configure advertised.listeners with the broker machine's LAN address and restart Kafka."
                        );
                    }
                }
                try (var socket = new Socket()) {
                    socket.connect(new InetSocketAddress(broker.host(), broker.port()), 2000);
                } catch (Exception error) {
                    throw new IllegalStateException(
                        "Cannot reach advertised broker " + broker.host() + ":" + broker.port(), error);
                }
            }

            var existing = admin.listTopics().names().get(7, TimeUnit.SECONDS);
            var missing = requiredTopics.stream().filter(topic -> !existing.contains(topic)).toList();
            if (!missing.isEmpty()) {
                throw new IllegalStateException(
                    "Missing lending topics: " + String.join(", ", missing)
                    + ". Create the lending topic preset in the Kafka portal or provision those topics on your broker."
                );
            }
            var topics = admin.describeTopics(requiredTopics).allTopicNames().get(7, TimeUnit.SECONDS);
            for (var topic : topics.values()) {
                if (topic.partitions().isEmpty() || topic.partitions().stream()
                    .anyMatch(partition -> partition.leader() == null || partition.leader().id() < 0)) {
                    throw new IllegalStateException("Kafka topic " + topic.name() + " has a partition without a leader.");
                }
            }
            System.out.println("Kafka ready at " + bootstrap + " (cluster "
                + admin.describeCluster().clusterId().get(7, TimeUnit.SECONDS) + ").");
        } catch (Exception error) {
            System.err.println("Kafka readiness check failed for " + bootstrap + ": " + error.getMessage());
            System.exit(1);
        }
    }
}
