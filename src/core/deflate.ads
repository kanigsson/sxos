with Inflate;

--  Raw DEFLATE (RFC 1951) data, as in a ZIP member, decoded by Inflate.Raw.
--  The caller owns buffers of Inflate's physical byte-array type. No
--  representation overlay or file-sized conversion temporary is needed.
--
--  Inflate.Raw's postcondition refers to proof-only ghost functions, so
--  the preview compiles this body without -gnata (preview.gpr).
package Deflate with SPARK_Mode => On is
   --  OK when the stream is valid and decodes to exactly Output'Length bytes.
   --  The vendor interface has no termination contract; do not infer one
   --  for this adapter. Run-time safety is proved against its public contract.
   procedure Decode
     (Input  : Inflate.Byte_Array;
      Output : in out Inflate.Byte_Array;
      OK     : out Boolean)
     with Global => null, Always_Terminates => False;
end Deflate;
