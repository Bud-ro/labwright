with Interfaces.C;

with Lw.Container;
with Lw.Document;
with Lw.Emit;
with Lw.Octets;
with Lw.Records;

package body Harness is

   use type Interfaces.C.size_t;
   use type System.Address;

   function Lw_Parse
     (Data : System.Address; Length : Interfaces.C.size_t; Flags : U32; Doc : out System.Address; Detail : System.Address)
      return Interfaces.C.int
   with Import, Convention => C, External_Name => "lw_parse";

   function Lw_Parse_Sections
     (File            : System.Address;
      File_Length     : Interfaces.C.size_t;
      Inflated        : System.Address;
      Inflated_Length : Interfaces.C.size_t;
      Loose           : System.Address;
      Count           : Interfaces.C.size_t;
      Flags           : U32;
      Doc             : out System.Address;
      Detail          : out U64) return Interfaces.C.int
   with Import, Convention => C, External_Name => "lw_parse_sections";

   function Lw_Emit
     (Doc             : System.Address;
      Edits           : System.Address;
      Count           : Interfaces.C.size_t;
      Payloads        : System.Address;
      Payloads_Length : Interfaces.C.size_t;
      Flags           : U32;
      Block           : out System.Address;
      Detail          : out U64) return Interfaces.C.int
   with Import, Convention => C, External_Name => "lw_emit";

   procedure Lw_Free (Block : System.Address) with
     Import, Convention => C, External_Name => "lw_free";

   function Alloc_Compressor (Level : Interfaces.C.int) return System.Address with
     Import, Convention => C, External_Name => "libdeflate_alloc_compressor";

   function Zlib_Compress
     (Compressor    : System.Address;
      Source        : System.Address;
      Source_Length : Interfaces.C.size_t;
      Target        : System.Address;
      Target_Length : Interfaces.C.size_t) return Interfaces.C.size_t
   with Import, Convention => C, External_Name => "libdeflate_zlib_compress";

   procedure Free_Compressor (Compressor : System.Address) with
     Import, Convention => C, External_Name => "libdeflate_free_compressor";

   Compression_Level : constant Interfaces.C.int := 6;
   Deflate_Slack : constant := 64;

   procedure Append (Target : in out Byte_Vectors.Vector; Source : Bytes) is
   begin
      for Value of Source loop
         Target.Append (Value);
      end loop;
   end Append;

   procedure Append_Be32 (Target : in out Byte_Vectors.Vector; Value : Offset) is
      Word : Bytes (0 .. Octets.Be32_Size - 1) := [others => 0];
   begin
      Octets.Put_Be32 (Word, 0, U32 (Value));
      Append (Target, Word);
   end Append_Be32;

   function To_Bytes (Source : Byte_Vectors.Vector) return Bytes is
      Result : Bytes (0 .. Offset (Source.Length) - 1);
   begin
      for I in Result'Range loop
         Result (I) := Source (Natural (I));
      end loop;
      return Result;
   end To_Bytes;

   function Text (Value : String) return Bytes is
      Result : Bytes (0 .. Value'Length - 1);
   begin
      for I in Result'Range loop
         Result (I) := Character'Pos (Value (Value'First + Natural (I)));
      end loop;
      return Result;
   end Text;

   function Tag_Word (Tag : Tag_Text) return U32 is (Octets.Be32 (Text (Tag), 0));

   procedure Append_Header (Target : in out Byte_Vectors.Vector; Data_Length : Offset; Info_Length : Offset) is
   begin
      Append (Target, Text ("RSRC" & ASCII.CR & ASCII.LF));
      Append (Target, [0, 3]);
      Append (Target, Text ("LVINLBVW"));
      Append_Be32 (Target, Container.Header_Size + Data_Length);
      Append_Be32 (Target, Info_Length);
      Append_Be32 (Target, Container.Header_Size);
      Append_Be32 (Target, Data_Length);
   end Append_Header;

   function Build_Rsrc (Blocks : Block_Vectors.Vector) return Bytes is
      use Ada.Strings.Unbounded;
      package Offset_Vectors is new Ada.Containers.Vectors (Natural, Offset);
      Block_List_Rel : constant Offset := Container.Min_Block_List_Rel;
      Block_Count    : constant Offset := Offset (Blocks.Length);
      Data           : Byte_Vectors.Vector;
      Sec_Rels       : Offset_Vectors.Vector;
      Names          : Byte_Vectors.Vector;
      Info           : Byte_Vectors.Vector;
      Result         : Byte_Vectors.Vector;
      Descriptors_At : Offset;
      Desc_Rel       : Offset;
      Section        : Natural := 0;
      Named          : Boolean;
   begin
      Names.Append (Fixture_Name'Length);
      Append (Names, Text (Fixture_Name));
      for Item of Blocks loop
         for Payload of Item.Sections loop
            while Offset (Data.Length) mod Lw.Emit.Alignment /= 0 loop
               Data.Append (0);
            end loop;
            Sec_Rels.Append (Offset (Data.Length));
            Append_Be32 (Data, Payload'Length);
            Append (Data, Payload);
         end loop;
      end loop;
      Descriptors_At := Block_List_Rel + Container.Word_Size + Block_Count * Container.Block_Entry_Size;
      Append_Be32 (Info, 0);
      Append_Be32 (Info, 0);
      Append_Be32 (Info, Container.Header_Size);
      Append_Be32 (Info, Block_List_Rel);
      Append_Be32 (Info, Descriptors_At + Offset (Sec_Rels.Length) * Container.Descriptor_Size);
      Append_Be32 (Info, Block_Count - 1);
      Desc_Rel := Descriptors_At - Block_List_Rel;
      for Item of Blocks loop
         Append (Info, Text (Item.Tag));
         Append_Be32 (Info, Offset (Item.Sections.Length) - 1);
         Append_Be32 (Info, Desc_Rel);
         Desc_Rel := Desc_Rel + Offset (Item.Sections.Length) * Container.Descriptor_Size;
      end loop;
      for Item of Blocks loop
         for Index in 1 .. Natural (Item.Sections.Length) loop
            Named := Index = Natural (Item.Sections.Length) and then Length (Item.Last_Name) /= 0 and then Section /= 0;
            Append_Be32 (Info, Offset (Records.To_U32 (Item.First_Id)) + Offset (Index - 1));
            Append_Be32
              (Info,
               (if Section = 0 then 0 elsif Named then Offset (Names.Length) else Offset (Container.Unnamed)));
            Append_Be32 (Info, 0);
            Append_Be32 (Info, Sec_Rels (Section));
            Append_Be32 (Info, Offset (Item.Word16));
            if Named then
               Names.Append (U8 (Length (Item.Last_Name)));
               Append (Names, Text (To_String (Item.Last_Name)));
            end if;
            Section := Section + 1;
         end loop;
      end loop;
      Append (Info, To_Bytes (Names));
      Append_Header (Result, Offset (Data.Length), Container.Header_Size + Offset (Info.Length));
      Append (Result, To_Bytes (Data));
      Append_Header (Result, Offset (Data.Length), Container.Header_Size + Offset (Info.Length));
      Append (Result, To_Bytes (Info));
      return To_Bytes (Result);
   end Build_Rsrc;

   function Fixture return Bytes is
      use Block_Vectors;
      use Section_Vectors;
   begin
      return
        Build_Rsrc
          (Block ("LVSR", Byte_Array'[1, 2, 3, 4] & Byte_Array'[5, 6])
           & Block
               ("LIBN",
                To_Vector (Text ("My.lvlib"), 1),
                First_Id  => Library_Id,
                Last_Name => Library_Name,
                Word16    => Library_Word16)
           & Block ("FTAB", To_Vector (Byte_Array'[9, 9, 9], 1)));
   end Fixture;

   function Deflated (Body_Bytes : Bytes) return Bytes is
      Capacity   : constant Offset := 2 * Body_Bytes'Length + Deflate_Slack;
      Result     : Bytes (0 .. Octets.Be32_Size + Capacity - 1) := [others => 0];
      Compressor : constant System.Address := Alloc_Compressor (Compression_Level);
      Length     : Interfaces.C.size_t;
   begin
      if Compressor = System.Null_Address then
         raise Storage_Error with "no compressor";
      end if;
      Octets.Put_Be32 (Result, 0, U32 (Body_Bytes'Length));
      Length :=
        Zlib_Compress
          (Compressor,
           Body_Bytes'Address,
           Interfaces.C.size_t (Body_Bytes'Length),
           Result (Octets.Be32_Size)'Address,
           Interfaces.C.size_t (Capacity));
      Free_Compressor (Compressor);
      if Length = 0 then
         raise Program_Error with "the compressor failed";
      end if;
      return Result (0 .. Octets.Be32_Size + Offset (Length) - 1);
   end Deflated;

   function Pattern (Length : Offset) return Bytes is
      Result : Bytes (0 .. Length - 1);
   begin
      for I in Result'Range loop
         Result (I) := U8 (I * 7 mod 251);
      end loop;
      return Result;
   end Pattern;

   function Parse (File : Bytes; Length : Offset; Flags : U32 := 0) return Outcome is
      Result : Outcome := (Result => Ok, Detail => 0, Block => System.Null_Address);
      Code   : constant Interfaces.C.int :=
        Lw_Parse (File'Address, Interfaces.C.size_t (Length), Flags, Result.Block, Result.Detail'Address);
   begin
      Result.Result := Status'Val (Code);
      return Result;
   end Parse;

   function Parse_Without_Detail (File : Bytes) return Status is
      Doc  : System.Address;
      Code : constant Interfaces.C.int :=
        Lw_Parse (File'Address, Interfaces.C.size_t (File'Length), 0, Doc, System.Null_Address);
   begin
      Lw_Free (Doc);
      return Status'Val (Code);
   end Parse_Without_Detail;

   function Parse_Sections (File : Bytes; Inflated : Bytes; Loose : Loose_Sections; Flags : U32 := 0) return Outcome
   is
      Result : Outcome := (Result => Ok, Detail => 0, Block => System.Null_Address);
      Code   : constant Interfaces.C.int :=
        Lw_Parse_Sections
          (File'Address,
           Interfaces.C.size_t (File'Length),
           Inflated'Address,
           Interfaces.C.size_t (Inflated'Length),
           Loose'Address,
           Interfaces.C.size_t (Loose'Length),
           Flags,
           Result.Block,
           Result.Detail);
   begin
      Result.Result := Status'Val (Code);
      return Result;
   end Parse_Sections;

   function Emit
     (Doc : System.Address; Edits : Tables.Edits; Payloads : Bytes; Payloads_Length : U64; Flags : U32)
      return Outcome
   is
      Result : Outcome := (Result => Ok, Detail => 0, Block => System.Null_Address);
      Code   : constant Interfaces.C.int :=
        Lw_Emit
          (Doc,
           Edits'Address,
           Interfaces.C.size_t (Edits'Length),
           Payloads'Address,
           Interfaces.C.size_t (Payloads_Length),
           Flags,
           Result.Block,
           Result.Detail);
   begin
      Result.Result := Status'Val (Code);
      return Result;
   end Emit;

   procedure Free (Block : System.Address) is
   begin
      Lw_Free (Block);
   end Free;

   function Block_Size (Block : System.Address) return Offset is
      Size : constant U64 with Import, Address => Block;
   begin
      return Offset (Size);
   end Block_Size;

   function Contents (Block : System.Address) return Bytes is
      View : constant Bytes (0 .. Block_Size (Block) - 1) with Import, Address => Block;
   begin
      return View;
   end Contents;

   function Emitted (Block : System.Address) return Bytes is
      Whole : constant Bytes := Contents (Block);
      Rest  : constant Bytes (0 .. Whole'Length - Lw.Emit.Bytes_Header_Size - 1) :=
        Whole (Lw.Emit.Bytes_Header_Size .. Whole'Last);
   begin
      return Rest;
   end Emitted;

   function Column_At (Doc : Bytes; Column : Column_Id) return Offset is
     (Offset (Octets.Host_U64 (Doc, Document.Column_Offsets_At + Octets.U64_Size * Column_Id'Pos (Column))));

   function Column_Length (Doc : Bytes; Column : Column_Id) return Offset is
     (Offset (Octets.Host_U64 (Doc, Document.Column_Lengths_At + Octets.U64_Size * Column_Id'Pos (Column))));

   Little_Endian : constant Boolean := System."=" (System.Default_Bit_Order, System.Low_Order_First);

   function Host_U16 (Doc : Bytes; At_Offset : Offset) return U32 is
     (if Little_Endian
      then U32 (Doc (At_Offset)) + Shift_Left (U32 (Doc (At_Offset + 1)), U8_Bits)
      else Shift_Left (U32 (Doc (At_Offset)), U8_Bits) + U32 (Doc (At_Offset + 1)));

   function Cell (Doc : Bytes; Column : Column_Id; Row : Offset) return U32 is
      Start : constant Offset := Column_At (Doc, Column);
   begin
      pragma Assert (Row < Column_Length (Doc, Column));
      return
        (case Column_Scalar (Column) is
           when Scalar_U8 => U32 (Doc (Start + Row)),
           when Scalar_U16 | Scalar_I16 => Host_U16 (Doc, Start + Octets.U16_Size * Row),
           when Scalar_U32 | Scalar_I32 => Octets.Host_U32 (Doc, Start + Octets.U32_Size * Row),
           when Scalar_F64 => raise Program_Error);
   end Cell;

   function Cells (Doc : Bytes; Column : Column_Id) return Word_List is
      Result : Word_List (0 .. Column_Length (Doc, Column) - 1);
   begin
      for Row in Result'Range loop
         Result (Row) := Cell (Doc, Column, Row);
      end loop;
      return Result;
   end Cells;

   function Slice (Source : Bytes; At_Offset : Offset; Length : Offset) return Bytes is
      Result : constant Bytes (0 .. Length - 1) := Source (At_Offset .. At_Offset + Length - 1);
   begin
      return Result;
   end Slice;

   function Arena (Doc : Bytes; Column : Arena_Column_Id) return Bytes is
     (Slice (Doc, Column_At (Doc, Column), Column_Length (Doc, Column)));

   function Name (Doc : Bytes) return Bytes is
     (Slice
        (Arena (Doc, Col_Arena_File),
         Offset (Cell (Doc, Col_Container_Name_At, 0)),
         Offset (Cell (Doc, Col_Container_Name_Len, 0))));

   function Section_Name (Doc : Bytes; Row : Offset) return Bytes is
     (Slice
        (Arena (Doc, Col_Arena_File),
         Offset (Cell (Doc, Col_Section_Name_At, Row)),
         Offset (Cell (Doc, Col_Section_Name_Len, Row))));

   function Stored (Doc : Bytes; Row : Offset) return Bytes is
     (Slice
        (Arena (Doc, Col_Arena_File),
         Offset (Cell (Doc, Col_Section_Stored_At, Row)),
         Offset (Cell (Doc, Col_Section_Stored_Len, Row))));

   function Section_Body (Doc : Bytes; Row : Offset) return Bytes is
     (Slice
        (Arena (Doc, (if Cell (Doc, Col_Section_Compressed, Row) /= 0 then Col_Arena_Inflated else Col_Arena_File)),
         Offset (Cell (Doc, Col_Section_Body_At, Row)),
         Offset (Cell (Doc, Col_Section_Body_Len, Row))));

   function Bits (Doc : Bytes; Column : Column_Id; Row : Offset) return U64 is
     (Octets.Host_U64 (Doc, Column_At (Doc, Column) + Octets.U64_Size * Row));

   function Strings_Text (Doc : Bytes; At_Offset : U32; Length : U32) return Bytes is
     (Slice (Arena (Doc, Col_Arena_Strings), Offset (At_Offset), Offset (Length)));

   procedure Add (Records : in out Byte_Vectors.Vector; Raw : Bytes) is
   begin
      Append (Records, Raw);
   end Add;

   function High (Value : U16) return U8 is (U8 (Shift_Right (Value, U8_Bits)));

   function Low (Value : U16) return U8 is (U8 (Value and U16 (U8'Last)));

   procedure Open (Records : in out Byte_Vectors.Vector; Class : U16; Oid : U16) is
   begin
      Add
        (Records,
         [Lw.Records.Lead_Open_First,
          Lw.Records.Group_Entry,
          Lw.Records.Header_Item_Count,
          Lw.Records.Type_Tag_Long,
          High (Class),
          Low (Class),
          Lw.Records.Type_Tag_Oid,
          High (Oid),
          Low (Oid)]);
   end Open;

   procedure Close (Records : in out Byte_Vectors.Vector) is
   begin
      Add (Records, [Lw.Records.Lead_Close_First, Lw.Records.Group_Entry]);
   end Close;

   procedure Group (Records : in out Byte_Vectors.Vector; Tag : U8) is
   begin
      Add (Records, [Lw.Records.Lead_Open_First, Tag, 0, Lw.Records.Type_Tag_Short]);
   end Group;

   procedure Counted (Records : in out Byte_Vectors.Vector; Opcode : U8; Payload : Bytes) is
   begin
      Add (Records, [Lw.Records.Lead_Record, Opcode, U8 (Payload'Length)]);
      Add (Records, Payload);
   end Counted;

   procedure Bounds (Records : in out Byte_Vectors.Vector; Top : I16; Left : I16; Bottom : I16; Right : I16) is
      Edges : constant array (Offset range 0 .. 3) of U16 :=
        [Lw.Records.To_U16 (Top), Lw.Records.To_U16 (Left), Lw.Records.To_U16 (Bottom), Lw.Records.To_U16 (Right)];
      Payload : Bytes (0 .. Lw.Records.Rect_Payload_Length - 1);
   begin
      for I in Edges'Range loop
         Payload (Octets.Be16_Size * I) := High (Edges (I));
         Payload (Octets.Be16_Size * I + 1) := Low (Edges (I));
      end loop;
      Counted (Records, Lw.Records.Opcode_Bounds, Payload);
   end Bounds;

   procedure Child_Ref (Records : in out Byte_Vectors.Vector; Oid : U16) is
   begin
      Add
        (Records,
         [Lw.Records.Lead_Ref,
          Lw.Records.Group_Entry,
          Lw.Records.Reference_Item_Count,
          Lw.Records.Type_Tag_Oid,
          High (Oid),
          Low (Oid)]);
   end Child_Ref;

   Lead_U8 : constant U8 := 16#24#;
   Lead_U16 : constant U8 := 16#44#;
   Lead_U32 : constant U8 := 16#84#;

   procedure Attr8 (Records : in out Byte_Vectors.Vector; Raw : U16; Value : U8) is
   begin
      Add (Records, [Lead_U8 or High (Raw), Low (Raw), Value]);
   end Attr8;

   procedure Attr16 (Records : in out Byte_Vectors.Vector; Raw : U16; Value : U16) is
   begin
      Add (Records, [Lead_U16 or High (Raw), Low (Raw), High (Value), Low (Value)]);
   end Attr16;

   procedure Attr32 (Records : in out Byte_Vectors.Vector; Raw : U16; Value : U32) is
      Word : Bytes (0 .. Octets.Be32_Size - 1) := [others => 0];
   begin
      Octets.Put_Be32 (Word, 0, Value);
      Add (Records, [Lead_U32 or High (Raw), Low (Raw)]);
      Add (Records, Word);
   end Attr32;

   function Heap_Body (Records : Byte_Vectors.Vector) return Bytes is
      Result : Byte_Vectors.Vector;
   begin
      Append_Be32 (Result, Offset (Records.Length));
      Append (Result, To_Bytes (Records));
      return To_Bytes (Result);
   end Heap_Body;

   function Loose_Heap (Tag : Tag_Text; Length : Offset) return Loose_Sections is
     ([(Tag        => Tag_Word (Tag),
        Index      => 0,
        Sec_Rel    => 0,
        Stored_At  => 0,
        Stored_Len => U32 (Length),
        Body_At    => 0,
        Body_Len   => U32 (Length),
        Compressed => 0)]);

   function Parse_Heap (Tag : Tag_Text; Content : Bytes) return Bytes is
      Result : constant Outcome :=
        Parse_Sections (Content, No_Bytes, Loose_Heap (Tag, Content'Length), Parse_Flag_Heaps);
   begin
      if Result.Result /= Ok then
         raise Program_Error with "a heap body is " & Result.Result'Image;
      end if;
      return Doc : constant Bytes := Contents (Result.Block) do
         Free (Result.Block);
      end return;
   end Parse_Heap;

end Harness;
