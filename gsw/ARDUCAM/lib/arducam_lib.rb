# Library for ARDUCAM Target
require 'cosmos'
require 'cosmos/script'

#
# Definitions
#
ARDUCAM_CMD_SLEEP = 0.25
ARDUCAM_RESPONSE_TIMEOUT = 5
ARDUCAM_TEST_LOOP_COUNT = 1
ARDUCAM_DEVICE_LOOP_COUNT = 5

#
# Functions
#
def get_arducam_hk()
    cmd("ARDUCAM CAM_SEND_HK_CC")
    wait_check_packet("ARDUCAM", "ARDUCAM_HK_TLM_T", 1, ARDUCAM_RESPONSE_TIMEOUT)
    sleep(ARDUCAM_CMD_SLEEP)
end

def arducam_cmd(*command)
    count = tlm("ARDUCAM ARDUCAM_HK_TLM_T COMMANDCOUNT") + 1

    if (count == 256)
        count = 0
    end

    cmd(*command)
    get_arducam_hk()
    current = tlm("ARDUCAM ARDUCAM_HK_TLM_T COMMANDCOUNT")
    if (current != count)
        # Try again
        cmd(*command)
        get_arducam_hk()
        current = tlm("ARDUCAM ARDUCAM_HK_TLM_T COMMANDCOUNT")
        if (current != count)
            # Third times the charm
            cmd(*command)
            get_arducam_hk()
            current = tlm("ARDUCAM ARDUCAM_HK_TLM_T COMMANDCOUNT")
        end
    end
    check("ARDUCAM ARDUCAM_HK_TLM_T COMMANDCOUNT >= #{count}")
end

def safe_arducam()
    get_arducam_hk()
end

def confirm_arducam_data()
    dev_cmd_cnt = tlm("ARDUCAM ARDUCAM_HK_TLM_T DEVICE_COUNT")
    dev_cmd_err_cnt = tlm("ARDUCAM ARDUCAM_HK_TLM_T DEVICE_ERR_COUNT")
    cmd("ARDUCAM CAM_EXP3_CC")
    get_arducam_hk()
    # Note these checks assume default simulator configuration
    check("ARDUCAM EXP_TLM_T CAM_FIFO_LENGTH >= 0")
    check("ARDUCAM EXP_TLM_T CAM_FIFO_DATA != NULL")
    get_arducam_hk()
    check("ARDUCAM ARDUCAM_HK_TLM_T DEVICE_COUNT >= #{dev_cmd_cnt}")
    check("ARDUCAM ARDUCAM_HK_TLM_T DEVICE_ERR_COUNT == #{dev_cmd_err_cnt}")
end

def confirm_arducam_data_loop()
    ARDUCAM_DEVICE_LOOP_COUNT.times do |n|
        confirm_arducam_data()
    end
end

#
# Simulator Functions
#
def arducam_prepare_ast()
    # Get to known state
    safe_arducam()

    # Confirm data
    confirm_arducam_data_loop()
end

def arducam_sim_set_status(status)
    cmd("SIM_CMDBUS_BRIDGE ARDUCAM_SIM_SET_STATUS with STATUS #{status}")
end

#
# cFS v7 CI_LAB drops a command whose CCSDS length does not match the size of the
# datagram it arrived in, before the command reaches the app, and reports the drop
# with event 8 (CI_LAB_INGEST_LEN_ERR_EID). Send the command and wait for that event.
#
def cmd_expect_ci_lab_len_drop(command, timeout = 5)
    id = subscribe_packet_data([["CFS", "CFE_EVS_PACKET"]])
    begin
        cmd(command)
        deadline = Time.now + timeout
        while Time.now < deadline
            begin
                packet = get_packet(id, true)
            rescue ThreadError
                # No new event yet
                sleep(0.1)
                next
            end
            next if packet.nil?
            if packet.read("PACKETID_APPNAME") == "CI_LAB_APP" and packet.read("PACKETID_EVENTID") == 8
                puts "CI_LAB dropped the command as expected: #{packet.read("MESSAGE").strip}"
                return
            end
        end
        raise CheckError, "No CI_LAB length mismatch event (EID 8) within #{timeout} s for: #{command}"
    ensure
        unsubscribe_packet_data(id)
    end
end
