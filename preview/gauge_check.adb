with Ada.Text_IO; use Ada.Text_IO;
with Bytes;
with Gauge;
with Gauge_Model;
with Status_Bar;

procedure Gauge_Check is
   package M renames Gauge_Model;
   use type Bytes.Byte;
   use type Bytes.Byte_Array;
   B : Status_Bar.Battery;
   Golden : Bytes.Byte_Array (16#10# .. 16#5F#);

   procedure Ready is
   begin
      M.Reset;
      M.Registers (Golden'Range) := Golden;
      M.Registers (16#0B#) := 16#80#;
   end Ready;
begin
   M.Reset;
   Gauge.Initialize;
   pragma Assert (M.Reported_Ready and then M.Uploads = 1 and then M.Writes = 84);
   pragma Assert (M.Pauses = 80 and then M.Registers (16#0B#) = 16#80#);
   pragma Assert (M.Registers (16#10#) = 16#50# and M.Registers (16#5F#) = 16#23#);
   Golden := M.Registers (Golden'Range);
   M.Reads := 0;
   M.Writes := 0;
   Gauge.Initialize;
   pragma Assert (M.Reported_Ready and then M.Writes = 0 and then M.Reads = 84);
   M.Charge := True;
   B := Gauge.Read;
   pragma Assert (B.Known and then B.Level = 57 and then B.Charging);

   --  Every failed profile read must stop without starting a rewrite.
   for Cut in 1 .. 83 loop
      Ready;
      M.Fail_Read := Cut;
      Gauge.Initialize;
      pragma Assert (not M.Reported_Ready and then M.Writes = 0);
      B := Gauge.Read;
      pragma Assert (B.Known and then B.Level = 57);
   end loop;

   --  Every upload/restart write failure is reported and recoverable.
   for Cut in 1 .. 84 loop
      M.Reset;
      M.Fail_Write := Cut;
      Gauge.Initialize;
      pragma Assert (not M.Reported_Ready and then M.Writes = Cut);
      M.Fail_Write := Natural'Last;
      B := Gauge.Read;
      pragma Assert (B.Known and then M.Registers (Golden'Range) = Golden);
   end loop;

   --  A damaged profile triggers a complete rewrite, with the flag last.
   Ready;
   M.Registers (16#35#) := M.Registers (16#35#) xor 1;
   Gauge.Initialize;
   pragma Assert (M.Reported_Ready and then M.Uploads = 1 and then M.Writes = 84);
   pragma Assert (M.Registers (Golden'Range) = Golden);

   --  Every possible percent/version byte is treated as untrusted input.
   for SOC in Bytes.Byte loop
      Ready;
      M.Registers (4) := SOC;
      Gauge.Initialize;
      B := Gauge.Read;
      pragma Assert (B.Known = (SOC <= 100));
      if B.Known then
         pragma Assert (B.Level = Natural (SOC));
      end if;
   end loop;
   for Version in Bytes.Byte loop
      Ready;
      M.Registers (0) := Version;
      Gauge.Initialize;
      B := Gauge.Read;
      pragma Assert (B.Known = (Version in 16#0D# | 16#0F#));
   end loop;

   Ready;
   M.Registers (4) := 255;
   Gauge.Initialize;
   pragma Assert (not M.Reported_Ready and then M.Reads = 115 and then M.Pauses = 3060);
   Ready;
   M.Registers (0) := 0;
   Gauge.Initialize;
   pragma Assert (not M.Reported_Ready and then M.Reads = 133 and then M.Pauses = 1060);

   --  A transient health-read error retains the independent charging flag
   --  and forces the next read through profile/health recovery.
   for Cut in 1 .. 3 loop
      Ready;
      Gauge.Initialize;
      M.Reads := 0;
      M.Fail_Read := Cut;
      M.Charge := True;
      B := Gauge.Read;
      pragma Assert (not B.Known and then B.Charging);
      M.Fail_Read := Natural'Last;
      B := Gauge.Read;
      pragma Assert (B.Known and then B.Charging);
   end loop;
   Put_Line ("gauge: profile reuse/upload, all read/write failures, byte bounds and retry limits passed");
end Gauge_Check;
