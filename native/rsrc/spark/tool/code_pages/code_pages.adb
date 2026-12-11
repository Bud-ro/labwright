with Ada.Command_Line;      use Ada.Command_Line;
with Ada.Streams;           use Ada.Streams;
with Ada.Streams.Stream_IO;
with Ada.Strings.Fixed;     use Ada.Strings.Fixed;
with Ada.Text_IO;           use Ada.Text_IO;
with GNAT.SHA256;
with Lw;
with Lw.Code_Pages;         use Lw.Code_Pages;

procedure Code_Pages is

   use type Lw.U16;

   subtype Page is Lw.Code_Pages.Page;

   Date_Key       : constant String := "# Date: ";
   Identifier_Key : constant String := "# Identifier: ";
   Comment        : constant Character := '#';
   Tab            : constant Character := ASCII.HT;
   Hex_Prefix     : constant String := "0x";
   Bmp_End        : constant := 16#1_0000#;

   function Index_Name (P : Page) return String is
     (case P is
        when Shift_Jis_Page    => "jis0208",
        when Gbk_Page          => "gb18030",
        when Big5_Page         => "big5",
        when Euc_Kr_Page       => "euc-kr",
        when Windows_1252_Page => "windows-1252");

   Words : array (0 .. Word_Count - 1) of Lw.U16 := [others => 0];

   Failed : Boolean := False;

   procedure Read (Dir : String; P : Page) is
      Name       : constant String := "index-" & Index_Name (P) & ".txt";
      F          : File_Type;
      Date       : String (1 .. 10) := [others => ' '];
      Identifier : String (1 .. 64) := [others => ' '];
   begin
      Open (F, In_File, Dir & "/" & Name);
      while not End_Of_File (F) loop
         declare
            Line : constant String := Get_Line (F);
            Cut  : constant Natural := Index (Line, [1 => Tab]);
         begin
            if Index (Line, Date_Key) = Line'First then
               Move (Line (Line'First + Date_Key'Length .. Line'Last), Date);
            elsif Index (Line, Identifier_Key) = Line'First then
               Move (Line (Line'First + Identifier_Key'Length .. Line'Last), Identifier);
            elsif Line'Length /= 0 and then Line (Line'First) /= Comment and then Cut /= 0 then
               declare
                  Code_At  : constant Natural := Index (Line (Cut + 1 .. Line'Last), Hex_Prefix) + Hex_Prefix'Length;
                  Code_To  : constant Natural := Index (Line (Code_At .. Line'Last), [1 => Tab]);
                  Code_End : constant Natural := (if Code_To = 0 then Line'Last else Code_To - 1);
                  Pointer  : constant Natural := Natural'Value (Line (Line'First .. Cut - 1));
                  Code     : constant Natural := Natural'Value ("16#" & Line (Code_At .. Code_End) & "#");
               begin
                  if Pointer >= First_Of (P) and then Pointer - First_Of (P) < Count_Of (P) and then Code < Bmp_End then
                     Words (At_Of (P) + Pointer - First_Of (P)) := Lw.U16 (Code);
                  end if;
               end;
            end if;
         end;
      end loop;
      Close (F);
      if Index (Source, " " & Name & " (" & Date & ", " & Identifier & ")") = 0 then
         Put_Line (Standard_Error, Name & " (" & Date & ", " & Identifier & ") is not named by Lw.Code_Pages.Source");
         Failed := True;
      end if;
   end Read;

   procedure Write (Path : String) is
      use Ada.Streams.Stream_IO;
      Bytes : Stream_Element_Array (0 .. 2 * Word_Count - 1);
      F     : Ada.Streams.Stream_IO.File_Type;
   begin
      for K in Words'Range loop
         Bytes (Stream_Element_Offset (2 * K)) := Stream_Element (Words (K) mod Lw.U8_Modulus);
         Bytes (Stream_Element_Offset (2 * K + 1)) := Stream_Element (Words (K) / Lw.U8_Modulus);
      end loop;
      Create (F, Out_File, Path);
      Write (F, Bytes);
      Close (F);
      declare
         Made : constant String := GNAT.SHA256.Digest (Bytes);
      begin
         Put_Line (Path & " " & Made);
         if Made /= Table_Digest then
            Put_Line (Standard_Error, "the table differs from Lw.Code_Pages.Table_Digest " & Table_Digest);
            Failed := True;
         end if;
      end;
   end Write;

begin
   if Argument_Count /= 2 then
      Put_Line (Standard_Error, "usage: code_pages INDEX_DIR OUT_FILE");
      Put_Line (Standard_Error, "  INDEX_DIR holds the index files of " & Source);
      Set_Exit_Status (Failure);
      return;
   end if;
   for P in Page loop
      Read (Argument (1), P);
   end loop;
   Write (Argument (2));
   if Failed then
      Set_Exit_Status (Failure);
   end if;
end Code_Pages;
