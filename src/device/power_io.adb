with Ada.Real_Time; use Ada.Real_Time;
with Interfaces;    use Interfaces;

with ESP32S3.GPIO;
with ESP32S3.Log; use ESP32S3.Log;
with ESP32S3.RTC;
with ESP32S3.RTC_IO;
with ESP32S3_Registers;
with ESP32S3_Registers.RTC_CNTL;
with ESP32S3_Registers.RTC_IO;

package body Power_IO with SPARK_Mode => Off is
   use type ESP32S3.RTC.Wake_Cause;
   use type ESP32S3_Registers.UInt32;

   Button_Pin : constant ESP32S3.GPIO.Pin_Id := 3;   --  active-low

   Rail_Pin      : constant ESP32S3.GPIO.Pin_Id := 1;
   Touch_Pin     : constant ESP32S3.GPIO.Pin_Id := 2;   --  active-low enable
   Card_Pin      : constant ESP32S3.GPIO.Pin_Id := 5;   --  active-low enable
   Panel_Rst_Pin : constant ESP32S3.GPIO.Pin_Id := 14;
   Cool_Pin      : constant ESP32S3.GPIO.Pin_Id := 8;   --  frontlight
   Warm_Pin      : constant ESP32S3.GPIO.Pin_Id := 9;

   Held : constant array (1 .. 6) of ESP32S3.GPIO.Pin_Id :=
     (Rail_Pin, Touch_Pin, Card_Pin, Panel_Rst_Pin, Cool_Pin, Warm_Pin);

   function Word (Kind : Mark_Kind) return ESP32S3.RTC.Word_Index is
     (if Kind = Resume then 0 else 3);

   --  The RTC_IO pad registers (GPIO n at TOUCH_PAD0 + 4 n): the sleep puts
   --  the button's pad under RTC control; a wake hands it back.
   type Pad_Array is array (Natural range 0 .. 21) of ESP32S3_Registers.UInt32
     with Volatile;
   Pads : Pad_Array
     with Volatile, Import,
          Address => ESP32S3_Registers.RTC_IO.RTC_IO_Periph.TOUCH_PAD0'Address;
   RTC_Mux : constant ESP32S3_Registers.UInt32 := 2**19;

   Wake : ESP32S3.RTC.Wake_Cause := ESP32S3.RTC.Power_On;
   function Milliseconds return Unsigned_64 is
      Whole : Seconds_Count;
      Part : Time_Span;
   begin
      --  Scale whole seconds in a modular integer, not Duration: scaling
      --  a long uptime as fixed-point seconds can overflow prematurely.
      Split (Clock, Whole, Part);
      return Unsigned_64'Mod (Whole) * 1000
        + Unsigned_64 (To_Duration (Part) * 1000.0);
   end Milliseconds;

   procedure Pause (Ms : Positive) is
   begin
      delay until Clock + Ada.Real_Time.Milliseconds (Ms);
   end Pause;

   procedure Configure (From_Deep_Sleep, Cold_Boot : out Boolean) is
   begin
      Wake := ESP32S3.RTC.Last_Wake;
      if Wake /= ESP32S3.RTC.Power_On then
         ESP32S3.RTC.Disable_Super_Watchdog;
      end if;
      Pads (Natural (Button_Pin)) := Pads (Natural (Button_Pin)) and not RTC_Mux;
      ESP32S3.GPIO.Configure
        (Button_Pin, ESP32S3.GPIO.Input, ESP32S3.GPIO.Pull_Up);
      Cold_Boot := Wake = ESP32S3.RTC.Power_On;
      From_Deep_Sleep := Wake = ESP32S3.RTC.Deep_Sleep_GPIO;
   end Configure;

   function Button_Down return Boolean is
   begin
      return not ESP32S3.GPIO.Read (Button_Pin);
   end Button_Down;

   function Read_Mark (Kind : Mark_Kind) return Unsigned_32 is
   begin
      return ESP32S3.RTC.Read (Word (Kind));
   end Read_Mark;

   procedure Write_Mark (Kind : Mark_Kind; Value : Unsigned_32) is
   begin
      ESP32S3.RTC.Write (Word (Kind), Value);
   end Write_Mark;

   procedure Release_Pads is
   begin
      for P of Held loop
         ESP32S3.RTC_IO.Release (P);
      end loop;
   end Release_Pads;

   procedure Hold (Pin : ESP32S3.GPIO.Pin_Id; Level : Boolean) is
   begin
      ESP32S3.GPIO.Configure (Pin, ESP32S3.GPIO.Output);
      ESP32S3.GPIO.Write (Pin, Level);
      ESP32S3.RTC_IO.Hold (Pin);
   end Hold;

   procedure Hold_Pads is
   begin
      Hold (Rail_Pin, True);
      Hold (Touch_Pin, True);
      Hold (Card_Pin, True);
      Hold (Panel_Rst_Pin, True);
      Hold (Cool_Pin, False);
      Hold (Warm_Pin, False);
   end Hold_Pads;

   procedure Prepare_Sleep is
   begin
      ESP32S3.RTC_IO.Enable_RTC_Input (Button_Pin);
      ESP32S3.RTC_IO.Set_Pull (Button_Pin, ESP32S3.RTC_IO.Up);
   end Prepare_Sleep;

   procedure Enter_Sleep is
   begin
      ESP32S3.RTC.Deep_Sleep_Until (Button_Pin, High => False);
      Put ("[power] deep sleep rejected, cause");
      Put (ESP32S3.RTC.Raw_Reject_Cause);
      Put_Line ("; restarting");
      Pause (100);
      Release_Pads;
      loop
         ESP32S3_Registers.RTC_CNTL.RTC_CNTL_Periph.OPTIONS0.SW_SYS_RST := True;
      end loop;
   end Enter_Sleep;

   procedure Log_Boot (Was_Off : Boolean) is
   begin
      Put_Line ("[power] boot: " & Wake'Image
                & (if Was_Off then ", turned on" else ""));
   end Log_Boot;

   procedure Log_Sleep (Off : Boolean) is
   begin
      Put_Line (if Off then "[power] off; a long press turns on"
                else "[power] deep sleep; the power button wakes");
   end Log_Sleep;
end Power_IO;
