# The AI interface: its socket and jobs (Foundation only), and what it does
# to the application (needs DISPLAY).
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_Agent_Server t_Agent_Jobs t_Agent_Controller

t_Agent_Server_OBJC_FILES = t_Agent_Server.m VEAgentTestClient.m \
	../../Agent/VEAgentServer.m ../../Agent/VEAgentSupport.m
t_Agent_Jobs_OBJC_FILES = t_Agent_Jobs.m VEAgentTestClient.m \
	../../Agent/VEAgentJobs.m ../../Agent/VEAgentSupport.m \
	../../Workers/VEBackgroundTask.m

t_Agent_Controller_OBJC_FILES = t_Agent_Controller.m VEAgentTestClient.m

-include GNUmakefile.preamble
include $(GNUSTEP_MAKEFILES)/test-tool.make
