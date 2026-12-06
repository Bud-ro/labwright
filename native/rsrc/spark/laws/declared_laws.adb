with Lw;      use Lw;
with Lw.Rows; use Lw.Rows;
with Lw.Store;
with Lw.Row_Places;

package body Declared_Laws is

   Stage_Shift  : constant := 2 ** 8;
   Byte_Range   : constant := 2 ** 8;
   First_Printable : constant := 16#20#;
   Delete       : constant := 16#7f#;
   Word         : constant := 4;
   Span_Size    : constant := 8;
   Version_At   : constant := 4;
   Body_Table_At : constant := 26;
   Body_At      : constant := 28;
   Section_Size : constant := 32;
   Tag_Libn     : constant U32 := 16#4c49_424e#;
   Texts_Slot   : constant := 4;
   Rest_Slot    : constant := 7;

   type Stage is (Development, Alpha, Beta, Release);

   Stage_Byte : constant array (Stage) of U64 :=
     [Development => 16#20#, Alpha => 16#40#, Beta => 16#60#, Release => 16#80#];

   function Stage_Of (Version : U64) return U64 is ((Version / Stage_Shift) mod Byte_Range);

   function Offset (T : Table_Id; Slot : Natural) return U64 is (U64 (Lw.Row_Places.Places (T).Items (Slot).Offset));

   procedure Save_Stage_Named (C : in out Context) is
      N    : U32;
      Rows : constant Byte_View_Access := Raw_Rows (C.Document, T_Save_Record, N);
      V    : U64;
   begin
      for K in 1 .. U64 (N) loop
         V := Field_Value (Rows, (K - 1) * U64 (Lw.Store.Row_Size (T_Save_Record)) + Version_At, Word);
         if (for all S in Stage => Stage_Of (V) /= Stage_Byte (S)) then
            Fail (C, T_Save_Record, U32 (K - 1), "version " & Hex (V) & " has stage byte " & Hex (Stage_Of (V)));
         end if;
      end loop;
   end Save_Stage_Named;

   procedure Version_Stages (C : in out Context) is
      N    : U32;
      Rows : constant Byte_View_Access := Raw_Rows (C.Document, T_Version, N);
   begin
      for K in 1 .. U64 (N) loop
         Tally (C, Stage_Of (Field_Value (Rows, (K - 1) * U64 (Lw.Store.Row_Size (T_Version)) + Version_At, Word)));
      end loop;
   end Version_Stages;

   procedure Libn_Clean (C : in out Context) is
      Ns, Nb, Nt : U32;
      Sections   : constant Byte_View_Access := Raw_Rows (C.Document, T_Section, Ns);
      Blocks     : constant Byte_View_Access := Raw_Rows (C.Document, T_Text_Block, Nb);
      Texts      : constant Byte_View_Access := Raw_Rows (C.Document, T_Text, Nt);
      Block      : U64;
      First, Cnt : U64;
      Content    : Span;
   begin
      for R in 1 .. U64 (Ns) loop
         if U32 (Field_Value (Sections, (R - 1) * Section_Size, Word)) = Tag_Libn
           and then Field_Value (Sections, (R - 1) * Section_Size + Body_Table_At, 2) = U64 (Code (T_Text_Block))
         then
            Block := Field_Value (Sections, (R - 1) * Section_Size + Body_At, Word) * U64 (Lw.Store.Row_Size (T_Text_Block));
            First := Field_Value (Blocks, Block + Offset (T_Text_Block, Texts_Slot), Word);
            Cnt := Field_Value (Blocks, Block + Offset (T_Text_Block, Texts_Slot) + Word, Word);
            for K in First .. First + Cnt - 1 loop
               exit when Cnt = 0;
               Content := (First => U32 (Field_Value (Texts, K * Span_Size, Word)),
                           Len => U32 (Field_Value (Texts, K * Span_Size + Word, Word)));
               declare
                  Bytes : constant String := Text (C, Content);
               begin
                  for J in Bytes'Range loop
                     if Character'Pos (Bytes (J)) < First_Printable or else Character'Pos (Bytes (J)) = Delete then
                        Fail (C, T_Text, U32 (K), "byte " & Hex (U64 (Character'Pos (Bytes (J)))) & " at"
                              & Img (U64 (J - Bytes'First)) & " of a library name");
                        exit;
                     end if;
                  end loop;
               end;
            end loop;
         end if;
      end loop;
   end Libn_Clean;

   procedure Link_Lists_Walked (C : in out Context) is
      N    : U32;
      Rows : constant Byte_View_Access := Raw_Rows (C.Document, T_Link_List, N);
      Rest : U64;
   begin
      for K in 1 .. U64 (N) loop
         Rest := Field_Value (Rows, (K - 1) * U64 (Lw.Store.Row_Size (T_Link_List)) + Offset (T_Link_List, Rest_Slot) + Word,
                              Word);
         if Rest /= 0 then
            Fail (C, T_Link_List, U32 (K - 1), "the walk stops" & Img (Rest) & " bytes short");
         end if;
      end loop;
   end Link_Lists_Walked;

end Declared_Laws;
