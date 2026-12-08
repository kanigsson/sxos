with Interfaces; use Interfaces;
with Ada.Real_Time; use Ada.Real_Time;
with ESP32S3.GPIO;
with ESP32S3.SPI;
with ESP32S3.GDMA;
with ESP32S3.Log; use ESP32S3.Log;

package body Display_IO with SPARK_Mode => Off is
   --  X4 Pro pinout from the hardware-confirmed FreeInk SDK profile.
   --  GPIO1 is the board's master peripheral rail and must be asserted before
   --  the display is initialized. The X4 Pro panel controller varies by batch;
   --  Probe_Controller reads the live UC81xx version register; this device
   --  reports LUT_VER=0x68 (UC8279, ZHX glass), a later batch 0x02 (QY glass).
   SCLK_Pin : constant ESP32S3.GPIO.Pin_Id := 12;
   MOSI_Pin : constant ESP32S3.GPIO.Pin_Id := 11;
   CS_Pin   : constant ESP32S3.GPIO.Pin_Id := 13;
   DC_Pin   : constant ESP32S3.GPIO.Pin_Id := 18;
   RST_Pin  : constant ESP32S3.GPIO.Pin_Id := 14;
   BUSY_Pin : constant ESP32S3.GPIO.Pin_Id := 6;
   Rail_Pin : constant ESP32S3.GPIO.Pin_Id := 1;

   type Probe_Bytes is array (Natural range <>) of Byte;
   --  DMA never sees flash constants, an arbitrary slice address, or a
   --  caller's stack. These library-level buffers live in internal SRAM,
   --  with a whole cache-line footprint for the HAL's typed overload.
   Tx, Rx : aliased ESP32S3.GDMA.DMA_Buffer (0 .. 4095) := (others => 0)
     with Alignment => ESP32S3.GDMA.DMA_Alignment;
   Session : ESP32S3.SPI.Session;
   Active : Boolean := False;
   Ready : Boolean := False;
   function Initialized return Boolean is (Ready);
   Started : Time := Time_First;

   function Selected return Boolean is (Active);

   procedure Begin_Data is
   begin
      ESP32S3.GPIO.Set (DC_Pin);
      ESP32S3.SPI.Acquire
        (Session, ESP32S3.SPI.SPI2, Mode => 0, Clock_Hz => 10_000_000,
         CS_Pin => CS_Pin);
      ESP32S3.SPI.Select_Device (Session, True);
      Active := True;
   end Begin_Data;

   procedure End_Data is
   begin
      ESP32S3.SPI.Select_Device (Session, False);
      ESP32S3.SPI.Release (Session);
      Active := False;
   end End_Data;

   procedure Send_Selected (Data : Mono_Frame.Byte_Array) is
   begin
      for I in 0 .. Data'Length - 1 loop
         Tx (I) := Data (Data'First + I);
      end loop;
      ESP32S3.SPI.Transfer (Session, Tx, Rx, Data'Length);
   end Send_Selected;

   procedure Send_Byte (Value : Byte) is
      S : ESP32S3.SPI.Session;
   begin
      ESP32S3.SPI.Acquire
        (S, ESP32S3.SPI.SPI2, Mode => 0, Clock_Hz => 10_000_000,
         CS_Pin => CS_Pin);
      ESP32S3.SPI.Select_Device (S, True);
      Tx (0) := Value;
      ESP32S3.SPI.Transfer (S, Tx, Rx, 1);
      ESP32S3.SPI.Select_Device (S, False);
      ESP32S3.SPI.Release (S);
   end Send_Byte;

   procedure Command (Code : Byte) is
   begin
      ESP32S3.GPIO.Clear (DC_Pin);
      Send_Byte (Code);
   end Command;

   procedure Data_Byte (Value : Byte) is
   begin
      ESP32S3.GPIO.Set (DC_Pin);
      Send_Byte (Value);
   end Data_Byte;

   procedure Wait_Ready (Timeout_Ms : Positive := 10_000) is
      Deadline : constant Time := Clock + Milliseconds (Timeout_Ms);
   begin
      --  SSD1677 BUSY is active-high while the controller is working.
      while ESP32S3.GPIO.Read (BUSY_Pin) loop
         if Clock >= Deadline then
            return;
         end if;
         delay until Clock + Milliseconds (10);
      end loop;
   end Wait_Ready;

   procedure Shift_Out (Value : Byte) is
   begin
      for Bit in reverse 0 .. 7 loop
         ESP32S3.GPIO.Write
           (MOSI_Pin, (Value and Shift_Left (Byte'(1), Bit)) /= 0);
         delay until Clock + Microseconds (1);
         ESP32S3.GPIO.Set (SCLK_Pin);
         delay until Clock + Microseconds (1);
         ESP32S3.GPIO.Clear (SCLK_Pin);
      end loop;
   end Shift_Out;

   function Shift_In return Byte is
      Value : Byte := 0;
   begin
      for Bit in 1 .. 8 loop
         delay until Clock + Microseconds (1);
         Value := Shift_Left (Value, 1);
         if ESP32S3.GPIO.Read (MOSI_Pin) then
            Value := Value or 1;
         end if;
         ESP32S3.GPIO.Set (SCLK_Pin);
         delay until Clock + Microseconds (1);
         ESP32S3.GPIO.Clear (SCLK_Pin);
      end loop;
      return Value;
   end Shift_In;

   procedure Read_Register (Code : Byte; Result : out Probe_Bytes) is
   begin
      ESP32S3.GPIO.Configure (MOSI_Pin, ESP32S3.GPIO.Output);
      ESP32S3.GPIO.Clear (CS_Pin);
      ESP32S3.GPIO.Clear (DC_Pin);
      Shift_Out (Code);
      ESP32S3.GPIO.Set (DC_Pin);
      ESP32S3.GPIO.Configure (MOSI_Pin, ESP32S3.GPIO.Input, ESP32S3.GPIO.Pull_Up);
      for I in Result'Range loop
         Result (I) := Shift_In;
      end loop;
      ESP32S3.GPIO.Set (CS_Pin);
      ESP32S3.GPIO.Configure (MOSI_Pin, ESP32S3.GPIO.Output);
   end Read_Register;

   function Probe_Controller return Byte is
      Status  : Probe_Bytes (0 .. 0);
      Version : Probe_Bytes (0 .. 4);
   begin
      --  UC8179/UC8279 share the UC81xx read registers 0x71/0x70; an SSD1677
      --  has no response and the pulled-up MOSI line reads all ones.
      ESP32S3.GPIO.Set (CS_Pin);
      ESP32S3.GPIO.Clear (SCLK_Pin);
      ESP32S3.GPIO.Clear (DC_Pin);
      ESP32S3.GPIO.Set (RST_Pin);
      delay until Clock + Milliseconds (2);
      ESP32S3.GPIO.Clear (RST_Pin);
      delay until Clock + Milliseconds (50);
      ESP32S3.GPIO.Set (RST_Pin);
      delay until Clock + Milliseconds (30);
      Read_Register (16#71#, Status);
      Read_Register (16#70#, Version);
      Put ("[x4] panel probe FLG=0x");
      Put_Hex (Unsigned_32 (Status (0)), 2);
      Put (" VER=");
      for I in 0 .. 4 loop
         Put_Hex (Unsigned_32 (Version (I)), 2);
         if I < 4 then
            Put (" ");
         end if;
      end loop;
      Put (" BUSY=");
      Put_Line (if ESP32S3.GPIO.Read (BUSY_Pin) then "high" else "low");
      return Version (2);
   end Probe_Controller;

   procedure Wait_UC_Idle (Timeout_Ms : Positive := 15_000) is
      Deadline : constant Time := Clock + Milliseconds (Timeout_Ms);
   begin
      --  UC8279 BUSY_N is low while active and high when idle.
      while not ESP32S3.GPIO.Read (BUSY_Pin) loop
         if Clock >= Deadline then
            Put_Line ("[x4] timeout waiting for UC8279 BUSY_N high");
            return;
         end if;
         delay until Clock + Milliseconds (10);
      end loop;
   end Wait_UC_Idle;

   procedure Wait_Refresh is
      Busy_Start : constant Time := Clock;
   begin
      while ESP32S3.GPIO.Read (BUSY_Pin)
        and then Clock < Busy_Start + Milliseconds (100)
      loop
         delay until Clock + Milliseconds (1);
      end loop;
      Wait_UC_Idle;
   end Wait_Refresh;

   procedure Reset_Panel (Low_Ms, High_Ms : Positive) is
   begin
      ESP32S3.GPIO.Clear (RST_Pin);
      delay until Clock + Milliseconds (Low_Ms);
      ESP32S3.GPIO.Set (RST_Pin);
      delay until Clock + Milliseconds (High_Ms);
   end Reset_Panel;

   procedure Pause (Ms : Positive) is
   begin
      delay until Clock + Milliseconds (Ms);
   end Pause;

   procedure Log (Message : String) is
   begin
      Put_Line (Message);
   end Log;

   procedure Start_Timer is
   begin
      Started := Clock;
   end Start_Timer;

   procedure Report_Time (Label : String) is
   begin
      Put ("[x4] " & Label & " refresh in ");
      Put (Integer (To_Duration (Clock - Started) * 1000.0));
      Put_Line (" ms");
   end Report_Time;

   procedure Initialize (Variant : out Byte) is
   begin
      --  Power the board peripherals before touching the EPD pins.
      ESP32S3.GPIO.Configure (Rail_Pin, ESP32S3.GPIO.Output);
      ESP32S3.GPIO.Set (Rail_Pin);
      delay until Clock + Milliseconds (10);

      ESP32S3.GPIO.Configure (CS_Pin, ESP32S3.GPIO.Output);
      ESP32S3.GPIO.Configure (DC_Pin, ESP32S3.GPIO.Output);
      ESP32S3.GPIO.Configure (RST_Pin, ESP32S3.GPIO.Output);
      ESP32S3.GPIO.Configure (BUSY_Pin, ESP32S3.GPIO.Input);
      ESP32S3.GPIO.Configure (SCLK_Pin, ESP32S3.GPIO.Output);
      ESP32S3.GPIO.Configure (MOSI_Pin, ESP32S3.GPIO.Output);
      ESP32S3.GPIO.Set (CS_Pin);
      ESP32S3.GPIO.Set (DC_Pin);
      ESP32S3.GPIO.Set (RST_Pin);
      ESP32S3.GPIO.Clear (SCLK_Pin);
      Variant := Probe_Controller;

      ESP32S3.SPI.Setup (ESP32S3.SPI.SPI2);
      ESP32S3.SPI.Configure_Pins
        (ESP32S3.SPI.SPI2, Sclk => SCLK_Pin, Mosi => MOSI_Pin,
         Miso => ESP32S3.GPIO.No_Pin);

      Ready := True;
   end Initialize;
end Display_IO;
