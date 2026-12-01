with Ada.Command_Line;
with Ada.Exceptions;
with Ada.Text_IO;
with System;

with Corpus;
with Harness;       use Harness;
with Lw;            use Lw;
with Lw.Records;
with Lw.Tables;     use Lw.Tables;

procedure Lw_Oom is

   use type System.Address;
   use type Corpus.Bytes_Access;
   use Block_Vectors;
   use Section_Vectors;

   Leaked : exception;
   Unexpected : exception;

   procedure Track (Failing_Call : I64) with
     Import, Convention => C, External_Name => "lw_oom_track";

   procedure Stop with
     Import, Convention => C, External_Name => "lw_oom_stop";

   procedure Resume with
     Import, Convention => C, External_Name => "lw_oom_resume";

   function Calls return I64 with
     Import, Convention => C, External_Name => "lw_oom_calls";

   function Live return I64 with
     Import, Convention => C, External_Name => "lw_oom_live";

   Never : constant I64 := 0;
   Deep_Levels : constant := 200;
   Dense_Items : constant := 400;
   Edited_Length : constant := 3000;

   type Call is (Parse_Call, Sections_Call, Emit_Call);

   Injected : Natural := 0;
   Absorbed : Natural := 0;

   function Run (Which : Call; File : Bytes; Doc : System.Address; Failing_Call : I64) return Outcome is
      Payload : constant Bytes := Pattern (Edited_Length);
      Result  : Outcome;
   begin
      Track (Failing_Call);
      case Which is
         when Parse_Call =>
            Result := Parse (File, Flags => Parse_Flag_Heaps);

         when Sections_Call =>
            Result :=
              Parse_Sections (File, No_Bytes, Loose_Heap ("BDHb", File'Length), Parse_Flag_Heaps);

         when Emit_Call =>
            Result :=
              Emit
                (Doc,
                 [(Sec_Rel => 0, Len => Edited_Length, Flags => Edit_Flag_Deflate)],
                 Payload,
                 Emit_Flag_Realign);
      end case;
      Stop;
      return Result;
   end Run;

   procedure Release (Which : Call; Result : Outcome; Failing_Call : I64) is
      Remaining : I64;
   begin
      Resume;
      Free (Result.Block);
      Remaining := Live;
      Stop;
      if Remaining /= 0 then
         raise Leaked with Which'Image & " with allocation" & Failing_Call'Image & " refused leaves" & Remaining'Image;
      end if;
   end Release;

   procedure Inject (Which : Call; File : Bytes; Doc : System.Address := System.Null_Address) is
      Whole  : constant Outcome := Run (Which, File, Doc, Never);
      Total  : constant I64 := Calls;
      Wanted : constant Bytes := (if Whole.Result = Ok then Contents (Whole.Block) else No_Bytes);
      Again  : Outcome;
   begin
      Release (Which, Whole, Never);
      if Whole.Result /= Ok then
         raise Unexpected with Which'Image & " is " & Whole.Result'Image;
      end if;
      for Failing_Call in 1 .. Total loop
         Again := Run (Which, File, Doc, Failing_Call);
         if Again.Result = Ok then
            if Contents (Again.Block) /= Wanted then
               raise Unexpected
                 with Which'Image & " with allocation" & Failing_Call'Image & " refused returns another block";
            end if;
            Absorbed := Absorbed + 1;
         elsif Again.Result /= Out_Of_Memory or else Again.Block /= System.Null_Address then
            raise Unexpected
              with Which'Image & " with allocation" & Failing_Call'Image & " refused is " & Again.Result'Image;
         end if;
         Release (Which, Again, Failing_Call);
         Injected := Injected + 1;
      end loop;
   end Inject;

   procedure Inject_File (File : Bytes) is
      Doc : constant Outcome := Parse (File);
   begin
      Inject (Parse_Call, File);
      if Doc.Result = Ok then
         Inject (Emit_Call, File, Doc.Block);
      end if;
      Free (Doc.Block);
   end Inject_File;

   function Deep_Heap return Bytes is
      R : Byte_Vectors.Vector;
   begin
      for Level in 1 .. Deep_Levels loop
         Open (R, Records.Bd_Class_Primitive, U16 (Level));
         Child_Ref (R, U16 (Level));
      end loop;
      for Level in 1 .. Deep_Levels loop
         Close (R);
      end loop;
      return Heap_Body (R);
   end Deep_Heap;

   function Dense_Heap return Bytes is
      R : Byte_Vectors.Vector;
   begin
      for Item in 1 .. Dense_Items loop
         Open (R, Records.Fp_Class_Enum_Ring, U16 (Item));
         Add (R, [Records.Lead_Record, Records.Opcode_String_Table, 2, 1, Character'Pos ('x')]);
         Close (R);
      end loop;
      return Heap_Body (R);
   end Dense_Heap;

begin
   Inject_File (Fixture (Embedded => False));
   Inject_File (Fixture (Embedded => True));
   Inject_File
     (Build_Rsrc
        (Block ("BDHb", To_Vector (Deflated (Deep_Heap), 1))
         & Block ("FPHb", To_Vector (Deflated (Dense_Heap), 1))
         & Block ("CONP", To_Vector (Pattern (Edited_Length), 1))));
   Inject (Sections_Call, Deep_Heap);
   Inject (Sections_Call, Dense_Heap);
   for Argument in 1 .. Ada.Command_Line.Argument_Count loop
      declare
         File : Corpus.Bytes_Access := Corpus.Read_Vi (Ada.Command_Line.Argument (Argument));
      begin
         if File /= null then
            Inject (Parse_Call, File.all);
            Corpus.Free (File);
         end if;
      end;
   end loop;
   Ada.Text_IO.Put_Line ("injected" & Injected'Image & " absorbed" & Absorbed'Image);
exception
   when Error : others =>
      Stop;
      Ada.Text_IO.Put_Line ("FAILED " & Ada.Exceptions.Exception_Information (Error));
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
end Lw_Oom;
