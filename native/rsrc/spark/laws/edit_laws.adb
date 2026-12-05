with Ada.Unchecked_Deallocation;
with Interfaces.C; use Interfaces.C;
with System;
with Lw;           use Lw;
with Lw.Rows;      use Lw.Rows;

package body Edit_Laws is

   use type System.Address;

   subtype Edit is System.Address;

   Emit_Inflated : constant int := 1;

   type Refusal is record
      Table : unsigned_short;
      Field : unsigned_short;
      Row   : unsigned;
      Rule  : unsigned;
   end record with
     Convention => C;

   type Bytes is array (Natural range <>) of aliased U8 with
     Convention => C;

   type Bytes_Access is access Bytes;

   procedure Free is new Ada.Unchecked_Deallocation (Bytes, Bytes_Access);

   type Opaque_Copy is array (Natural range <>) of aliased Opaque_Row with
     Convention => C;

   type Resize is (Longer, Shorter);

   function Emit (D : Doc; Form : int; Into : System.Address; Cap : size_t; Len : access size_t) return Status with
     Import, Convention => C, External_Name => "lw_emit";

   function Parse (Image : System.Address; Len : size_t; Out_Doc : access Doc) return Status with
     Import, Convention => C, External_Name => "lw_parse";

   procedure Release (D : Doc) with
     Import, Convention => C, External_Name => "lw_release";

   function Edit_Begin (Base : Doc; Out_Edit : access Edit) return Status with
     Import, Convention => C, External_Name => "lw_edit_begin";

   function Edit_Bytes (E : Edit; Data : System.Address; Len : size_t; At_Span : access Span) return Status with
     Import, Convention => C, External_Name => "lw_edit_bytes";

   function Edit_Table (E : Edit; Table : unsigned_short; Data : System.Address; Count : unsigned) return Status with
     Import, Convention => C, External_Name => "lw_edit_table";

   function Edit_Commit (E : Edit; Out_Doc : access Doc; Why : access Refusal) return Status with
     Import, Convention => C, External_Name => "lw_edit_commit";

   procedure Edit_Abort (E : Edit) with
     Import, Convention => C, External_Name => "lw_edit_abort";

   package Sections is new Rows_Of (Section_Row, T_Section);
   package Opaques is new Rows_Of (Opaque_Row, T_Opaque);

   Table_Sample    : constant := 16;
   Opaque_Sample   : constant := 8;
   Guess_Bytes     : constant := 2 ** 20;
   Word            : constant := 4;
   Data_Offset     : constant := 32;
   Info_Offset_At  : constant := 16;
   Block_List      : constant := 16#34#;
   Entries         : constant := Block_List + Word;
   Block_Entry     : constant := 12;
   Count_Minus_One : constant := 4;
   Desc_Rel        : constant := 8;
   Descriptor      : constant := 20;
   Sec_Rel         : constant := 12;
   Byte_Bits       : constant := 8;

   function Image_Of (D : Doc; Guess : Natural) return Bytes_Access is
      Len    : aliased size_t := 0;
      Buffer : Bytes_Access := new Bytes (0 .. Guess - 1);
      Result : Status := Emit (D, Emit_Inflated, Buffer (0)'Address, size_t (Guess), Len'Access);
   begin
      if Result = Buffer_Too_Small then
         Free (Buffer);
         Buffer := new Bytes (0 .. Natural (Len) - 1);
         Result := Emit (D, Emit_Inflated, Buffer (0)'Address, Len, Len'Access);
      end if;
      if Result /= Ok then
         Free (Buffer);
         return null;
      end if;
      if Natural (Len) /= Buffer'Length then
         declare
            Exact : constant Bytes_Access := new Bytes'(Buffer (0 .. Natural (Len) - 1));
         begin
            Free (Buffer);
            return Exact;
         end;
      end if;
      return Buffer;
   end Image_Of;

   function Be32 (B : Bytes; At_Byte : Natural; Found : in out Boolean) return Natural is
      V : Natural := 0;
   begin
      if not Found or else At_Byte + Word > B'Length then
         Found := False;
         return 0;
      end if;
      for K in 0 .. Word - 1 loop
         V := V * 2 ** Byte_Bits + Natural (B (At_Byte + K));
      end loop;
      return V;
   end Be32;

   function Section_Count (B : Bytes) return Natural is
      Found  : Boolean := True;
      Info   : constant Natural := Be32 (B, Info_Offset_At, Found);
      Blocks : constant Natural := Be32 (B, Info + Block_List, Found) + 1;
      Total  : Natural := 0;
   begin
      for K in 0 .. Blocks - 1 loop
         exit when not Found;
         Total := Total + Be32 (B, Info + Entries + K * Block_Entry + Count_Minus_One, Found) + 1;
      end loop;
      return (if Found then Total else 0);
   end Section_Count;

   procedure Body_Of (B : Bytes; Section : Natural; First, Len : out Natural; Found : out Boolean) is
      Info   : Natural;
      Blocks : Natural;
      Seen   : Natural := 0;
   begin
      First := 0;
      Len := 0;
      Found := True;
      Info := Be32 (B, Info_Offset_At, Found);
      Blocks := Be32 (B, Info + Block_List, Found) + 1;
      for K in 0 .. Blocks - 1 loop
         exit when not Found;
         declare
            Entry_At : constant Natural := Info + Entries + K * Block_Entry;
            N        : constant Natural := Be32 (B, Entry_At + Count_Minus_One, Found) + 1;
         begin
            if Section < Seen + N then
               declare
                  D  : constant Natural := Info + Block_List + Be32 (B, Entry_At + Desc_Rel, Found) + (Section - Seen) * Descriptor;
                  At_Body : constant Natural := Data_Offset + Be32 (B, D + Sec_Rel, Found);
               begin
                  Len := Be32 (B, At_Body, Found);
                  First := At_Body + Word;
                  Found := Found and then First + Len <= B'Length;
                  return;
               end;
            end if;
            Seen := Seen + N;
         end;
      end loop;
      Found := False;
   end Body_Of;

   procedure Identity_Edit (C : in out Context; Base : Bytes; List : Table_List) is
      E       : aliased Edit := System.Null_Address;
      Result  : aliased Doc := No_Doc;
      Why     : aliased Refusal;
      Again   : Bytes_Access;
      Subject : constant String := (if List'Length = 1 then Table_Name (List (List'First)) else "every stored table");
   begin
      if Edit_Begin (C.Document, E'Access) /= Ok then
         raise Storage_Error;
      end if;
      for T of List loop
         declare
            N : U32;
            P : constant Byte_View_Access := Raw_Rows (C.Document, T, N);
         begin
            if Edit_Table (E, unsigned_short (Header_Code (T)), P (0)'Address, unsigned (N)) /= Ok then
               Edit_Abort (E);
               Fail (C, T, None, "the identity edit is not taken");
               return;
            end if;
         end;
      end loop;
      if Edit_Commit (E, Result'Access, Why'Access) /= Ok then
         Fail (C, T_File, 0, "the identity edit of " & Subject & " is refused under rule " & Img (U64 (Why.Rule)));
         return;
      end if;
      Again := Image_Of (Result, Base'Length);
      if Again = null then
         Fail (C, T_File, 0, "the identity edit of " & Subject & " does not emit");
      elsif Again.all /= Base then
         Fail (C, T_File, 0, "the identity edit of " & Subject & " emits " & Img (U64 (Again'Length)) & " bytes for " & Img (U64 (Base'Length)));
      end if;
      Free (Again);
      Release (Result);
   end Identity_Edit;

   procedure Identity_Edits (C : in out Context) is
      Base   : Bytes_Access := Image_Of (C.Document, Guess_Bytes);
      List   : Table_List (1 .. Stored_Table'Pos (Stored_Table'Last) + 1);
      Filled : Natural := 0;
   begin
      if Base = null then
         Fail (C, T_File, 0, "the document does not emit");
         return;
      end if;
      for T in Stored_Table loop
         if Count_Of (C.Document, T) /= 0 then
            Filled := Filled + 1;
            List (Filled) := T;
         end if;
      end loop;
      Identity_Edit (C, Base.all, List (1 .. Filled));
      if C.File mod Table_Sample = 0 then
         for K in 1 .. Filled loop
            Identity_Edit (C, Base.all, List (K .. K));
         end loop;
      end if;
      Free (Base);
   end Identity_Edits;

   procedure Check_Sections (C : in out Context; Before, After, Wanted : Bytes; Edited : Natural; How : Resize) is
      N : constant Natural := Section_Count (Before);
   begin
      if Section_Count (After) /= N then
         Fail (C, T_Section, U32 (Edited), "a " & How'Image & " body emits " & Img (U64 (Section_Count (After))) & " sections for " & Img (U64 (N)));
         return;
      end if;
      for K in 0 .. N - 1 loop
         declare
            A_First, A_Len, B_First, B_Len : Natural;
            A_Found, B_Found               : Boolean;
         begin
            Body_Of (Before, K, A_First, A_Len, A_Found);
            Body_Of (After, K, B_First, B_Len, B_Found);
            if not (A_Found and then B_Found) then
               Fail (C, T_Section, U32 (K), "an emission has no body here");
               return;
            end if;
            if (if K = Edited then After (B_First .. B_First + B_Len - 1) /= Wanted
                else After (B_First .. B_First + B_Len - 1) /= Before (A_First .. A_First + A_Len - 1))
            then
               Fail (C, T_Section, U32 (K), "a " & How'Image & " body of section " & Img (U64 (Edited)) & " changes this one");
            end if;
         end;
      end loop;
   end Check_Sections;

   procedure Check_Reparse (C : in out Context; Image : Bytes; Edited : Natural; How : Resize) is
      Again  : aliased Doc := No_Doc;
      Second : Bytes_Access;
   begin
      if Parse (Image (Image'First)'Address, Image'Length, Again'Access) /= Ok then
         Fail (C, T_Section, U32 (Edited), "a " & How'Image & " body emits a file that does not parse");
         return;
      end if;
      Second := Image_Of (Again, Image'Length);
      if Second = null then
         Fail (C, T_Section, U32 (Edited), "a " & How'Image & " body re-parses to a document that does not emit");
      elsif Second.all /= Image then
         Fail (C, T_Section, U32 (Edited), "a " & How'Image & " body re-parses to a document that emits other bytes");
      end if;
      Free (Second);
      Release (Again);
   end Check_Reparse;

   procedure Resized_Opaque (C : in out Context) is
      N_Sections, N_Opaque : U32;
      S     : constant Sections.Row_Access := Sections.Get (C, N_Sections);
      O     : constant Opaques.Row_Access := Opaques.Get (C, N_Opaque);
      First : Natural := Natural'Last;
      Base  : Bytes_Access;
   begin
      if C.File mod Opaque_Sample /= 0 then
         return;
      end if;
      for K in 0 .. Row_Index'Base (N_Sections) - 1 loop
         if S (K).Body_Table = Code (T_Opaque) then
            First := Natural (K);
            exit;
         end if;
      end loop;
      if First = Natural'Last then
         return;
      end if;
      Base := Image_Of (C.Document, Guess_Bytes);
      if Base = null then
         Fail (C, T_File, 0, "the document does not emit");
         return;
      end if;
      declare
         Row  : constant Natural := Natural (S (Row_Index (First)).Head);
         Old  : constant String := Text (C, O (Row_Index (Row)).Content);
         Copy : Opaque_Copy (0 .. Natural (N_Opaque) - 1);
      begin
         for K in Copy'Range loop
            Copy (K) := O (Row_Index (K));
         end loop;
         for How in Resize loop
            if How = Longer or else Old'Length > 0 then
               declare
                  Wanted : Bytes (0 .. (if How = Longer then Old'Length else Old'Length - 2)) := [others => 0];
                  E      : aliased Edit := System.Null_Address;
                  Placed : aliased Span;
                  Result : aliased Doc := No_Doc;
                  Why    : aliased Refusal;
                  Edited : Bytes_Access;
               begin
                  for K in 0 .. Natural'Min (Old'Length, Wanted'Length) - 1 loop
                     Wanted (K) := U8 (Character'Pos (Old (Old'First + K)));
                  end loop;
                  if Edit_Begin (C.Document, E'Access) /= Ok
                    or else Edit_Bytes (E, (if Wanted'Length = 0 then System.Null_Address else Wanted (0)'Address), Wanted'Length, Placed'Access) /= Ok
                  then
                     raise Storage_Error;
                  end if;
                  Copy (Row).Content := Placed;
                  if Edit_Table (E, unsigned_short (Header_Code (T_Opaque)), Copy (0)'Address, unsigned (Copy'Length)) /= Ok then
                     raise Storage_Error;
                  end if;
                  if Edit_Commit (E, Result'Access, Why'Access) /= Ok then
                     Fail (C, T_Section, U32 (First), "a " & How'Image & " body is refused under rule " & Img (U64 (Why.Rule)));
                  else
                     Edited := Image_Of (Result, Base'Length + 1);
                     if Edited = null then
                        Fail (C, T_Section, U32 (First), "a " & How'Image & " body does not emit");
                     else
                        Check_Sections (C, Base.all, Edited.all, Wanted, First, How);
                        Check_Reparse (C, Edited.all, First, How);
                        Free (Edited);
                     end if;
                     Release (Result);
                  end if;
               end;
            end if;
         end loop;
      end;
      Free (Base);
   end Resized_Opaque;

end Edit_Laws;
