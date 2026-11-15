with Ada.Real_Time; use Ada.Real_Time;
with Interfaces; use Interfaces;
with ESP32S3.GPIO;
with ESP32S3.I2C;
with ESP32S3.Log; use ESP32S3.Log;

package body Touch_IO with SPARK_Mode => Off is
   use ESP32S3.I2C;
   Sda_Pin : constant ESP32S3.GPIO.Pin_Id := 39;
   Scl_Pin : constant ESP32S3.GPIO.Pin_Id := 38;
   Int_Pin : constant ESP32S3.GPIO.Pin_Id := 10;
   Rst_Pin : constant ESP32S3.GPIO.Pin_Id := 4;
   Power_Pin : constant ESP32S3.GPIO.Pin_Id := 2;
   Rail_Pin : constant ESP32S3.GPIO.Pin_Id := 1;
   Bus : Session;
   Active : Boolean := False;
   function Selected return Boolean is (Active);

   procedure Configure is
   begin
      --  Rails first: the GT911 needs the GPIO1 master rail HIGH and its own
      --  ACTIVE-LOW enable on GPIO2 driven LOW, or it never ACKs.
      ESP32S3.GPIO.Configure (Rail_Pin, ESP32S3.GPIO.Output);
      ESP32S3.GPIO.Set (Rail_Pin);
      ESP32S3.GPIO.Configure (Power_Pin, ESP32S3.GPIO.Output);
      ESP32S3.GPIO.Clear (Power_Pin);
      delay until Clock + Milliseconds (50);

      ESP32S3.I2C.Setup (I2C0, 400_000);
      ESP32S3.I2C.Configure_Pins (I2C0, Scl => Scl_Pin, Sda => Sda_Pin);

   end Configure;

   procedure Reset (Int_Level : Boolean) is
   begin
      --  The INT level while RST rises selects the strapped I2C address.
      --  The GT911 also self-loads its internal config during this dance;
      --  shortening it below ~100 ms leaves the controller silent.
      ESP32S3.GPIO.Configure (Int_Pin, ESP32S3.GPIO.Output);
      ESP32S3.GPIO.Configure (Rst_Pin, ESP32S3.GPIO.Output);
      ESP32S3.GPIO.Clear (Rst_Pin);
      ESP32S3.GPIO.Write (Int_Pin, Int_Level);
      delay until Clock + Milliseconds (10);
      ESP32S3.GPIO.Set (Rst_Pin);
      delay until Clock + Milliseconds (10);
      ESP32S3.GPIO.Write (Int_Pin, Int_Level);
      delay until Clock + Milliseconds (50);
      ESP32S3.GPIO.Configure (Int_Pin, ESP32S3.GPIO.Input);
      delay until Clock + Milliseconds (50);
   end Reset;

   procedure Probe (Addr : Address; OK : out Boolean) is
      Local : Session;
   begin
      Acquire (Local, I2C0);
      Write (Local, Slave_Address (Addr), (1 .. 0 => 0), OK);
      Release (Local);
   end Probe;

   procedure Log_Found (Addr : Bytes.Byte) is
   begin
      if Addr /= 0 then
         Put ("[tp] GT911 found at 0x");
         Put_Hex (Unsigned_32 (Addr), 2);
         Put_Line ("");
      else
         Put_Line ("[tp] GT911 absent; touch input disabled");
      end if;
   end Log_Found;

   procedure Begin_Report is
   begin
      Acquire (Bus, I2C0);
      Active := True;
   exception
      when others =>
         End_Report;
         raise;
   end Begin_Report;

   procedure End_Report is
   begin
      Release (Bus);
      Active := False;
   end End_Report;

   procedure Read_Status (Addr : Address; Value : out Bytes.Byte; OK : out Boolean) is
      Rx : Byte_Array (1 .. 1) := (others => 0);
   begin
      Write_Read (Bus, Slave_Address (Addr), (16#81#, 16#4E#), Rx, OK);
      Value := (if OK then Bytes.Byte (Rx (1)) else 0);
   exception
      when others =>
         --  The session spans several calls; retain the HAL's scope-exit
         --  cleanup guarantee if one of those calls raises.
         End_Report;
         raise;
   end Read_Status;

   procedure Read_Point (Addr : Address; Value : out Point_Bytes; OK : out Boolean) is
      Rx : Byte_Array (0 .. 7) := (others => 0);
   begin
      Write_Read (Bus, Slave_Address (Addr), (16#81#, 16#50#), Rx, OK);
      for I in Value'Range loop
         Value (I) := (if OK then Bytes.Byte (Rx (I)) else 0);
      end loop;
   exception
      when others =>
         --  The session spans several calls; retain the HAL's scope-exit
         --  cleanup guarantee if one of those calls raises.
         End_Report;
         raise;
   end Read_Point;

   procedure Acknowledge (Addr : Address) is
      OK : Boolean;
   begin
      Write (Bus, Slave_Address (Addr), (16#81#, 16#4E#, 16#00#), OK);
   exception
      when others =>
         --  The session spans several calls; retain the HAL's scope-exit
         --  cleanup guarantee if one of those calls raises.
         End_Report;
         raise;
   end Acknowledge;
end Touch_IO;
