with Lw.Rows; use Lw.Rows;

package Lw.Store with
  Pure,
  Always_Terminates
is

   subtype Stored is Table_Id range T_Data_Space .. T_Text_Record;

   subtype Declared_Head is Table_Id range T_Text_Block .. T_Text_Record;

   function Is_Stored_Head (Body_Table : U16) return Boolean is
     (Body_Table = Code (T_Link_List)
      or else (Body_Table in Code (Declared_Head'First) .. Code (Declared_Head'Last)
               and then Table_Id'Val (Body_Table) not in T_Font | T_Picture_Chunk | T_Tag_Entry | T_Metafile_Record));

   Max_Row : constant := 120;

   Word_Size : constant := 4;

   Span_Size : constant := 2 * Word_Size;

   subtype Row_Image is Bytes (0 .. Max_Row - 1);

   Blank : constant Row_Image := [others => 0];

   type Size_Table is array (Stored) of Big;

   Row_Size : constant Size_Table :=
     [T_Data_Space => 20, T_Data_Slot => 20, T_Link_List => 44, T_Link => 12, T_Link_Part => 28,
      T_Text_Block => 48, T_Number_Block => 28, T_Digest => 20, T_Version => 36, T_Save_Record => 88,
      T_History => 52, T_Font_Table => 28, T_Font => 24, T_Type_Ref => 24, T_Icon => 16, T_Image => 56,
      T_Picture => 64, T_Picture_Chunk => 12, T_Code => 32, T_Tag_Store => 36, T_Tag_Entry => 16, T_Print => 120,
      T_Metafile => 104, T_Metafile_Record => 12, T_Text_Record => 56];

   type Where_Field is (Region, Capacity, Filled);

   Where_Fields : constant := 3;

   Where_Len : constant := (Stored'Pos (Stored'Last) - Stored'Pos (Stored'First) + 1) * Where_Fields;

   function Slot (T : Stored; F : Where_Field) return Big is
     ((Stored'Pos (T) - Stored'Pos (Stored'First)) * Where_Fields + Where_Field'Pos (F));

   function Region_Of (Where : Words; T : Stored) return Big is (Big (Where (Slot (T, Region)))) with
     Pre => Where'Length >= Where_Len;

   function Cap (Where : Words; T : Stored) return Big is (Big (Where (Slot (T, Capacity)))) with
     Pre => Where'Length >= Where_Len;

   function Count (Where : Words; T : Stored) return Big is (Big (Where (Slot (T, Filled)))) with
     Pre => Where'Length >= Where_Len;

   function Placed (Room : Big; Where : Words; T : Stored) return Boolean is
     (Count (Where, T) <= Cap (Where, T) and then Cap (Where, T) <= Room
      and then Fits (Room, Region_Of (Where, T), Cap (Where, T) * Row_Size (T)))
   with Pre => Where'Length >= Where_Len and then Room in 0 .. U32_Last;

   function Laid_Out (Room : Big; Where : Words) return Boolean is
     (Where'Length >= Where_Len and then Room in 0 .. U32_Last and then (for all T in Stored => Placed (Room, Where, T)));

   function Same_Regions (Before : Words; After : Words) return Boolean is
     (Before'Length = After'Length and then Before'Length >= Where_Len
      and then (for all T in Stored =>
                  Region_Of (Before, T) = Region_Of (After, T) and then Cap (Before, T) = Cap (After, T)))
   with Ghost;

   function Has_Room (Where : Words; T : Stored) return Boolean is (Count (Where, T) < Cap (Where, T)) with
     Pre => Where'Length >= Where_Len;

   function Load (Store : Bytes; Where : Words; T : Stored; R : Big) return Row_Image with
     Pre => Laid_Out (Store'Length, Where) and then R in 0 .. Cap (Where, T) - 1;

   procedure Save (Store : in out Bytes; Where : Words; T : Stored; R : Big; Image : Row_Image) with
     Pre => Laid_Out (Store'Length, Where) and then R in 0 .. Cap (Where, T) - 1;

   procedure Append (Store : in out Bytes; Where : in out Words; T : Stored; Image : Row_Image; Ok : out Boolean) with
     Pre  => Laid_Out (Store'Length, Where),
     Post => Laid_Out (Store'Length, Where) and then Same_Regions (Where'Old, Where)
       and then (for all U in Stored => (if U /= T then Count (Where, U) = Count (Where'Old, U)))
       and then Count (Where, T) = Count (Where'Old, T) + (if Ok then 1 else 0);

   procedure Truncate (Room : Big; Where : in out Words; T : Stored; To : Big) with
     Pre  => Laid_Out (Room, Where) and then To in 0 .. Count (Where, T),
     Post => Laid_Out (Room, Where) and then Same_Regions (Where'Old, Where) and then Count (Where, T) = To
       and then (for all U in Stored => (if U /= T then Count (Where, U) = Count (Where'Old, U)));

   type Place is record
      Offset : Big;
      Size   : Big;
   end record;

   type Place_List is array (Natural range <>) of Place;

   Max_Places : constant := 25;

   subtype Place_Count is Natural range 0 .. Max_Places;

   type Place_Array is array (Natural range 0 .. Max_Places - 1) of Place;

   type Place_Desc is record
      Count : Place_Count;
      Items : Place_Array;
   end record;

   function Pack (L : Place_List) return Place_Desc with
     Pre => L'Length <= Max_Places and then L'First = 0;

   function Places (T : Table_Id) return Place_Desc is
     (case T is
        when T_Word => Pack ([(0, 4)]),
        when T_Text => Pack ([(0, 8)]),
        when T_Data_Space => Pack ([(0, 4), (4, 8), (12, 8)]),
        when T_Data_Slot => Pack ([(0, 4), (4, 8), (12, 8)]),
        when T_Link_List => Pack ([(0, 4), (4, 2), (6, 2), (8, 4), (12, 8), (20, 8), (28, 8), (36, 8)]),
        when T_Link => Pack ([(0, 4), (4, 8)]),
        when T_Link_Part => Pack ([(0, 2), (2, 2), (4, 4), (8, 4), (12, 8), (20, 8)]),
        when T_Text_Block => Pack ([(0, 4), (4, 4), (8, 4), (12, 8), (20, 8), (28, 8), (36, 4), (40, 8)]),
        when T_Number_Block => Pack ([(0, 4), (4, 4), (8, 4), (12, 8), (20, 8)]),
        when T_Digest => Pack ([(0, 4), (4, 4), (8, 4), (12, 8)]),
        when T_Version => Pack ([(0, 4), (4, 4), (8, 2), (10, 2), (12, 8), (20, 8), (28, 8)]),
        when T_Save_Record => Pack ([(0, 4), (4, 4), (8, 4), (12, 4), (16, 4), (20, 4), (24, 4), (28, 4), (32, 4), (36, 4), (40, 2), (42, 2),
           (44, 2), (46, 2), (48, 2), (50, 2), (52, 2), (54, 2), (56, 8), (64, 8), (72, 8), (80, 8)]),
        when T_History => Pack ([(0, 4), (4, 4), (8, 4), (12, 4), (16, 4), (20, 4), (24, 4), (28, 2), (30, 2), (32, 2), (34, 2), (36, 8),
           (44, 8)]),
        when T_Font_Table => Pack ([(0, 4), (4, 2), (6, 2), (8, 2), (10, 2), (12, 8), (20, 8)]),
        when T_Font => Pack ([(0, 4), (4, 2), (6, 1), (7, 1), (8, 2), (10, 2), (12, 2), (14, 2), (16, 8)]),
        when T_Type_Ref => Pack ([(0, 4), (4, 4), (8, 4), (12, 4), (16, 8)]),
        when T_Icon => Pack ([(0, 4), (4, 4), (8, 8)]),
        when T_Image => Pack ([(0, 4), (4, 4), (8, 2), (10, 2), (12, 2), (14, 2), (16, 4), (20, 4), (24, 8), (32, 8), (40, 8), (48, 8)]),
        when T_Picture => Pack ([(0, 4), (4, 4), (8, 4), (12, 4), (16, 4), (20, 4), (24, 4), (28, 4), (32, 4), (36, 2), (38, 2), (40, 2),
           (42, 2), (44, 2), (46, 2), (48, 8), (56, 8)]),
        when T_Picture_Chunk => Pack ([(0, 4), (4, 8)]),
        when T_Code => Pack ([(0, 4), (4, 4), (8, 4), (12, 4), (16, 4), (20, 4), (24, 8)]),
        when T_Tag_Store => Pack ([(0, 4), (4, 4), (8, 4), (12, 8), (20, 8), (28, 8)]),
        when T_Tag_Entry => Pack ([(0, 8), (8, 8)]),
        when T_Print => Pack ([(0, 4), (4, 4), (8, 4), (12, 4), (16, 4), (20, 4), (24, 4), (28, 4), (32, 4), (36, 4), (40, 4), (44, 2),
           (46, 2), (48, 2), (50, 2), (52, 2), (54, 2), (56, 8), (64, 8), (72, 8), (80, 8), (88, 8), (96, 8),
           (104, 8), (112, 8)]),
        when T_Metafile => Pack ([(0, 4), (4, 4), (8, 4), (12, 4), (16, 4), (20, 4), (24, 4), (28, 4), (32, 4), (36, 4), (40, 4), (44, 4),
           (48, 2), (50, 2), (52, 4), (56, 4), (60, 4), (64, 4), (68, 4), (72, 4), (76, 4), (80, 8), (88, 8), (96, 8)]),
        when T_Metafile_Record => Pack ([(0, 4), (4, 8)]),
        when T_Text_Record => Pack ([(0, 4), (4, 4), (8, 4), (12, 4), (16, 2), (18, 2), (20, 2), (22, 2), (24, 8), (32, 8), (40, 8), (48, 8)]),
        when others => Pack ([]));

   function Readable (P : Place) return Boolean is (P.Size in 1 .. Word_Size and then Fits (Max_Row, P.Offset, P.Size));

   function Get (Image : Row_Image; P : Place) return U32 with
     Pre => Readable (P);

   procedure Set (Image : in out Row_Image; P : Place; Value : U32) with
     Pre => Readable (P);

   function Word_At (Offset : Big) return Place is ((Offset, Word_Size));

   function Get_Span (Image : Row_Image; Offset : Big) return Span is
     ((First => Get (Image, Word_At (Offset)), Len => Get (Image, Word_At (Offset + Word_Size))))
   with Pre => Fits (Max_Row, Offset, Span_Size);

   procedure Set_Span (Image : in out Row_Image; Offset : Big; Value : Span) with
     Pre => Fits (Max_Row, Offset, Span_Size);

end Lw.Store;
