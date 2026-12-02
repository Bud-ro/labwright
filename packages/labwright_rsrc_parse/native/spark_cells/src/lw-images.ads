with Lw.Cells;
with Lw.Descriptors;
with Lw.Octets;

package Lw.Images with
  Pure,
  Always_Terminates
is

   use Lw.Cells;
   use Lw.Descriptors;

   type Status is (Ok, Malformed, Too_Large, Wrong_Size, No_Room, Not_Reproduced);

   type Image_Part is
     (Format_Version,
      File_Type,
      Creator,
      Reserved_0,
      Reserved_1,
      Reserved_2,
      Name_Order,
      Data_Order,
      Blocks,
      Sections,
      Info_Header,
      Info_Pad,
      Trailer);

   subtype Word_Part is Image_Part range File_Type .. Reserved_2;

   subtype Order_Part is Image_Part range Name_Order .. Data_Order;

   type Section_Part is (Id, Word16, Content, Name);

   Image_Arity : constant := Image_Part'Pos (Image_Part'Last) + 1;
   Plain_Arity : constant := Section_Part'Pos (Name);
   Named_Arity : constant := Plain_Arity + 1;

   Word_Size : constant := Octets.Be32_Size;
   Alignment : constant := Word_Size;
   Header_Size : constant := 32;
   Magic_Length : constant := 6;
   Format_Version_At : constant := 6;
   File_Type_At : constant := 8;
   Creator_At : constant := 12;
   Info_Offset_At : constant := 16;
   Info_Size_At : constant := 20;
   Data_Offset_At : constant := 24;
   Data_Size_At : constant := 28;
   Reserved_0_At : constant := Header_Size;
   Reserved_1_At : constant := Reserved_0_At + Word_Size;
   Reserved_2_At : constant := Reserved_1_At + Word_Size;
   Block_List_Rel_At : constant := 16#2c#;
   Name_Table_Rel_At : constant := 16#30#;
   Block_List_Rel : constant := 16#34#;
   Entries_Rel : constant := Block_List_Rel + Word_Size;
   Entry_Size : constant := 3 * Word_Size;
   Entry_Count_At : constant := Word_Size;
   Entry_Rel_At : constant := 2 * Word_Size;
   Unnamed : constant U32 := U32'Last;
   Unset : constant U64 := U64'Last;

   Magic : constant Bytes := [16#52#, 16#53#, 16#52#, 16#43#, 16#0d#, 16#0a#];

   function Rooted (S : Store; R : Position) return Boolean is
     (Linked (S) and then R in S'Range and then Kind_Of (S (R)) = Image and then Count (S (R)) = Image_Arity);

   function Part (S : Store; R : Position; P : Image_Part) return Position is (Child (S, R, Image_Part'Pos (P))) with
     Pre => Rooted (S, R);

   function Is_Int (C : Cell; W : Word) return Boolean is (Kind_Of (C) = Int and then C.Lead = Word'Pos (W));

   function Is_List (C : Cell) return Boolean is (Kind_Of (C) = List);

   function Is_Empty (C : Cell) return Boolean is (Kind_Of (C) = List and then Count (C) = 0);

   function Section_Count (S : Store; R : Position) return Offset is (Count (S (Part (S, R, Sections)))) with
     Pre => Rooted (S, R);

   function Block_Count (S : Store; R : Position) return Offset is (Count (S (Part (S, R, Blocks)))) with
     Pre => Rooted (S, R);

   function Shaped (S : Store; R : Position) return Boolean with
     Post =>
       (if Shaped'Result
        then
          Rooted (S, R)
          and then Is_Int (S (Part (S, R, Format_Version)), Be16_Word)
          and then (for all P in Word_Part => Is_Int (S (Part (S, R, P)), Be32_Word))
          and then Is_List (S (Part (S, R, Sections)))
          and then Section_Count (S, R) >= 1
          and then Is_List (S (Part (S, R, Blocks)))
          and then Block_Count (S, R) >= 1
          and then
            (for all P in Order_Part =>
               Is_List (S (Part (S, R, P)))
               and then (Count (S (Part (S, R, P))) = 0 or else Count (S (Part (S, R, P))) = Section_Count (S, R)))
          and then
            (Is_Empty (S (Part (S, R, Info_Header)))
             or else
               (Kind_Of (S (Part (S, R, Info_Header))) = Typed_Array
                and then Count (S (Part (S, R, Info_Header))) = Header_Size))
          and then
            (Is_Empty (S (Part (S, R, Info_Pad)))
             or else (Is_Int (S (Part (S, R, Info_Pad)), Be32_Word) and then S (Part (S, R, Info_Pad)).A < Alignment))
          and then (Is_Empty (S (Part (S, R, Trailer))) or else Kind_Of (S (Part (S, R, Trailer))) = Opaque));

   function Section_Cell (S : Store; R : Position; K : Offset) return Position with
     Pre  => Shaped (S, R) and then K in 0 .. Section_Count (S, R) - 1,
     Post =>
       Section_Cell'Result < R
       and then Kind_Of (S (Section_Cell'Result)) = Section
       and then Count (S (Section_Cell'Result)) in Plain_Arity .. Named_Arity;

   function Named (S : Store; R : Position; K : Offset) return Boolean is
     (Count (S (Section_Cell (S, R, K))) = Named_Arity)
   with Pre => Shaped (S, R) and then K in 0 .. Section_Count (S, R) - 1;

   function Field (S : Store; R : Position; K : Offset; F : Section_Part) return Position with
     Pre  => Shaped (S, R) and then K in 0 .. Section_Count (S, R) - 1 and then (if F = Name then Named (S, R, K)),
     Post =>
       Field'Result < R
       and then
         (case F is
            when Id | Word16 => Is_Int (S (Field'Result), Be32_Word),
            when Content => True,
            when Name => Kind_Of (S (Field'Result)) = Text and then Has_Pascal (S (Field'Result)));

   function Block_Cell (S : Store; R : Position; Bk : Offset) return Position with
     Pre  => Shaped (S, R) and then Bk in 0 .. Block_Count (S, R) - 1,
     Post =>
       Block_Cell'Result < R
       and then Kind_Of (S (Block_Cell'Result)) = Block
       and then Count (S (Block_Cell'Result)) >= 1;

   function Order_Of (S : Store; R : Position; P : Order_Part; J : Offset) return Offset with
     Pre  => Shaped (S, R) and then J in 0 .. Section_Count (S, R) - 1,
     Post =>
       Order_Of'Result in 0 .. Section_Count (S, R) - 1
       and then (if Count (S (Part (S, R, P))) = 0 then Order_Of'Result = J);

   function Stored_Copy (S : Store; R : Position) return Boolean is
     (Kind_Of (S (Part (S, R, Info_Header))) = Typed_Array)
   with Pre => Rooted (S, R);

   function Stored_Pad (S : Store; R : Position) return Boolean is (Kind_Of (S (Part (S, R, Info_Pad))) = Int) with
     Pre => Rooted (S, R);

   function Name_Length (S : Store; R : Position; K : Offset) return Offset is
     (if Named (S, R, K) then Count (S (Field (S, R, K, Name))) + 1 else 0)
   with Pre => Shaped (S, R) and then K in 0 .. Section_Count (S, R) - 1;

   function Pad (X : Offset) return Offset is ((Alignment - X mod Alignment) mod Alignment);

   function Align (X : Offset) return Offset is (Sat (X, Pad (X)));

   function Gap (S : Store; R : Position; J : Offset; Ends : Offset) return Offset is
     (if J = Section_Count (S, R) - 1 and then Stored_Pad (S, R) then Offset (S (Part (S, R, Info_Pad)).A)
      else Pad (Ends))
   with Pre => Shaped (S, R), Post => Gap'Result < Alignment;

   function Table_Rel (S : Store; R : Position) return Offset is
     (Entries_Rel + Entry_Size * Block_Count (S, R) + Descriptor_Size * Section_Count (S, R))
   with Pre => Rooted (S, R);

   function Entry_Rel (Bk : Offset) return Offset is (Entries_Rel + Entry_Size * Bk) with
     Pre => Bk <= U32_Last;

   function Descriptor_Rel (S : Store; R : Position; K : Offset) return Offset is
     (Entries_Rel + Entry_Size * Block_Count (S, R) + Descriptor_Size * K)
   with Pre => Rooted (S, R) and then K <= U32_Last;

   function Content_Size (S : Store; R : Position; K : Offset) return Offset is (Size (S, Field (S, R, K, Content)))
   with Ghost, Pre => Shaped (S, R) and then K in 0 .. Section_Count (S, R) - 1;

   function Data_At (S : Store; R : Position; J : Offset) return Offset with
     Ghost,
     Pre                => Shaped (S, R) and then J in 0 .. Section_Count (S, R),
     Subprogram_Variant => (Decreases => J);

   function Section_End (S : Store; R : Position; J : Offset) return Offset is
     (Sat (Sat (Data_At (S, R, J), Word_Size), Content_Size (S, R, Order_Of (S, R, Data_Order, J))))
   with Ghost, Pre => Shaped (S, R) and then J in 0 .. Section_Count (S, R) - 1;

   function Info_At (S : Store; R : Position) return Offset is (Data_At (S, R, Section_Count (S, R))) with
     Ghost,
     Pre => Shaped (S, R);

   function Name_At (S : Store; R : Position; J : Offset) return Offset with
     Ghost,
     Pre                => Shaped (S, R) and then J in 0 .. Section_Count (S, R),
     Subprogram_Variant => (Decreases => J);

   function Before (S : Store; R : Position; Bk : Offset) return Offset with
     Ghost,
     Pre                => Shaped (S, R) and then Bk in 0 .. Block_Count (S, R),
     Subprogram_Variant => (Decreases => Bk);

   function Table_At (S : Store; R : Position) return Offset is (Sat (Info_At (S, R), Table_Rel (S, R))) with
     Ghost,
     Pre => Shaped (S, R);

   function Names_End (S : Store; R : Position) return Offset is
     (Sat (Table_At (S, R), Name_At (S, R, Section_Count (S, R))))
   with Ghost, Pre => Shaped (S, R);

   function Trailer_Size (S : Store; R : Position) return Offset is (Size (S, Part (S, R, Trailer))) with
     Ghost,
     Pre => Shaped (S, R);

   function Image_End (S : Store; R : Position) return Offset is (Sat (Names_End (S, R), Trailer_Size (S, R))) with
     Ghost,
     Pre => Shaped (S, R);

   procedure Lemma_Data_First (S : Store; R : Position) with
     Ghost,
     Pre  => Shaped (S, R),
     Post => Data_At (S, R, 0) = Header_Size;

   procedure Lemma_Data_Step (S : Store; R : Position; J : Offset) with
     Ghost,
     Pre  => Shaped (S, R) and then J in 0 .. Section_Count (S, R) - 1,
     Post => Data_At (S, R, J + 1) = Sat (Section_End (S, R, J), Gap (S, R, J, Section_End (S, R, J)));

   procedure Lemma_Name_First (S : Store; R : Position) with
     Ghost,
     Pre  => Shaped (S, R),
     Post => Name_At (S, R, 0) = 0;

   procedure Lemma_Name_Step (S : Store; R : Position; J : Offset) with
     Ghost,
     Pre  => Shaped (S, R) and then J in 0 .. Section_Count (S, R) - 1,
     Post => Name_At (S, R, J + 1) = Sat (Name_At (S, R, J), Name_Length (S, R, Order_Of (S, R, Name_Order, J)));

   procedure Lemma_Before_First (S : Store; R : Position) with
     Ghost,
     Pre  => Shaped (S, R),
     Post => Before (S, R, 0) = 0;

   procedure Lemma_Before_Step (S : Store; R : Position; Bk : Offset) with
     Ghost,
     Pre  => Shaped (S, R) and then Bk in 0 .. Block_Count (S, R) - 1,
     Post => Before (S, R, Bk + 1) = Sat (Before (S, R, Bk), Count (S (Block_Cell (S, R, Bk))));

   function Covers_Upto (S : Store; R : Position; P : Order_Part; K : Offset; Upto : Offset) return Boolean is
     (for some J in 0 .. Upto - 1 => Order_Of (S, R, P, J) = K)
   with Ghost, Pre => Shaped (S, R) and then Upto <= Section_Count (S, R);

   function Covers (S : Store; R : Position; P : Order_Part; K : Offset) return Boolean is
     (Covers_Upto (S, R, P, K, Section_Count (S, R)))
   with Ghost, Pre => Shaped (S, R);

   function Covered (S : Store; R : Position; P : Order_Part) return Boolean is
     (for all K in 0 .. Section_Count (S, R) - 1 => Covers (S, R, P, K))
   with Ghost, Pre => Shaped (S, R);

   function Distinct_Upto (S : Store; R : Position; P : Order_Part; Upto : Offset) return Boolean is
     (for all J in 0 .. Upto - 1 => (for all U in 0 .. J - 1 => Order_Of (S, R, P, U) /= Order_Of (S, R, P, J)))
   with Ghost, Pre => Shaped (S, R) and then Upto <= Section_Count (S, R);

   function Permuted (S : Store; R : Position; P : Order_Part) return Boolean is
     (Covered (S, R, P) and then Distinct_Upto (S, R, P, Section_Count (S, R)))
   with Ghost, Pre => Shaped (S, R);

   function Orders_Valid (S : Store; R : Position) return Boolean is
     (Permuted (S, R, Data_Order) and then Permuted (S, R, Name_Order))
   with Ghost, Pre => Shaped (S, R);

   function Rank (S : Store; R : Position; P : Order_Part; K : Offset) return Offset with
     Ghost,
     Pre  => Shaped (S, R) and then K in 0 .. Section_Count (S, R) - 1 and then Covers (S, R, P, K),
     Post => Rank'Result in 0 .. Section_Count (S, R) - 1 and then Order_Of (S, R, P, Rank'Result) = K;

   function Data_Placed (S : Store; R : Position) return Boolean is
     (Info_At (S, R) <= U32_Last
      and then
        (for all J in 0 .. Section_Count (S, R) =>
           Header_Size <= Data_At (S, R, J) and then Data_At (S, R, J) <= Info_At (S, R)))
   with Ghost, Pre => Shaped (S, R);

   function Names_Placed (S : Store; R : Position) return Boolean is
     (Image_End (S, R) <= U32_Last
      and then
        (for all J in 0 .. Section_Count (S, R) => Name_At (S, R, J) <= Name_At (S, R, Section_Count (S, R))))
   with Ghost, Pre => Shaped (S, R);

   function Blocks_Placed (S : Store; R : Position) return Boolean is
     (Before (S, R, Block_Count (S, R)) = Section_Count (S, R)
      and then (for all Bk in 0 .. Block_Count (S, R) => Before (S, R, Bk) <= Section_Count (S, R)))
   with Ghost, Pre => Shaped (S, R);

   function Well_Formed (S : Store; Pool : Bytes; R : Position) return Boolean is
     (Shaped (S, R)
      and then Sound (S, Pool)
      and then Orders_Valid (S, R)
      and then Data_Placed (S, R)
      and then Names_Placed (S, R)
      and then Blocks_Placed (S, R))
   with Ghost;

   procedure Lemma_Layout (S : Store; R : Position) with
     Ghost,
     Pre  => Shaped (S, R) and then Data_Placed (S, R) and then Names_Placed (S, R),
     Post =>
       Header_Size <= Info_At (S, R)
       and then Info_At (S, R) + Header_Size <= Info_At (S, R) + Entries_Rel
       and then Info_At (S, R) + Entries_Rel <= Info_At (S, R) + Descriptor_Rel (S, R, 0)
       and then Info_At (S, R) + Descriptor_Rel (S, R, 0) <= Table_At (S, R)
       and then Table_At (S, R) = Info_At (S, R) + Table_Rel (S, R)
       and then Names_End (S, R) = Table_At (S, R) + Name_At (S, R, Section_Count (S, R))
       and then Image_End (S, R) = Names_End (S, R) + Trailer_Size (S, R)
       and then Image_End (S, R) <= U32_Last;

   function Header_Parts (S : Store; Pool : Bytes; R : Position; B : Bytes; At_Offset : Offset) return Boolean is
     (Octets.Fits (B, At_Offset, Header_Size)
      and then Header_Size <= Info_At (S, R)
      and then Info_At (S, R) <= Names_End (S, R)
      and then Names_End (S, R) <= U32_Last
      and then (for all J in At_Offset .. At_Offset + Magic_Length - 1 => B (J) = Magic (J - At_Offset))
      and then Encodes (S, Pool, Part (S, R, Format_Version), B, At_Offset + Format_Version_At)
      and then Encodes (S, Pool, Part (S, R, File_Type), B, At_Offset + File_Type_At)
      and then Encodes (S, Pool, Part (S, R, Creator), B, At_Offset + Creator_At)
      and then Word_Image (U32 (Info_At (S, R)), B, At_Offset + Info_Offset_At)
      and then Word_Image (U32 (Names_End (S, R) - Info_At (S, R)), B, At_Offset + Info_Size_At)
      and then Word_Image (Header_Size, B, At_Offset + Data_Offset_At)
      and then Word_Image (U32 (Info_At (S, R) - Header_Size), B, At_Offset + Data_Size_At))
   with Ghost, Pre => Shaped (S, R) and then Sound (S, Pool);

   function Header_Image (S : Store; Pool : Bytes; R : Position; B : Bytes; At_Offset : Offset) return Boolean with
     Ghost,
     Pre => Shaped (S, R) and then Sound (S, Pool);

   procedure Lemma_Header_Fold (S : Store; Pool : Bytes; R : Position; B : Bytes; At_Offset : Offset) with
     Ghost,
     Pre  => Shaped (S, R) and then Sound (S, Pool) and then Header_Parts (S, Pool, R, B, At_Offset),
     Post => Header_Image (S, Pool, R, B, At_Offset);

   procedure Lemma_Header_Unfold (S : Store; Pool : Bytes; R : Position; B : Bytes; At_Offset : Offset) with
     Ghost,
     Pre  => Shaped (S, R) and then Sound (S, Pool) and then Header_Image (S, Pool, R, B, At_Offset),
     Post => Header_Parts (S, Pool, R, B, At_Offset);

   function Copy_Image (S : Store; Pool : Bytes; R : Position; B : Bytes) return Boolean is
     (if Stored_Copy (S, R) then Encodes (S, Pool, Part (S, R, Info_Header), B, Info_At (S, R))
      else Header_Image (S, Pool, R, B, Info_At (S, R)))
   with Ghost, Pre => Shaped (S, R) and then Sound (S, Pool);

   function Section_Parts (S : Store; Pool : Bytes; R : Position; B : Bytes; J : Offset) return Boolean is
     (Data_At (S, R, J + 1) <= B'Length
      and then Data_At (S, R, J + 1) <= U32_Last
      and then Section_End (S, R, J) <= Data_At (S, R, J + 1)
      and then Word_Image (U32 (Content_Size (S, R, Order_Of (S, R, Data_Order, J))), B, Data_At (S, R, J))
      and then
        Encodes (S, Pool, Field (S, R, Order_Of (S, R, Data_Order, J), Content), B, Data_At (S, R, J) + Word_Size)
      and then Zeros (B, Section_End (S, R, J), Data_At (S, R, J + 1)))
   with Ghost, Pre => Shaped (S, R) and then Sound (S, Pool) and then J in 0 .. Section_Count (S, R) - 1;

   function Section_Image (S : Store; Pool : Bytes; R : Position; B : Bytes; J : Offset) return Boolean with
     Ghost,
     Pre => Shaped (S, R) and then Sound (S, Pool) and then J in 0 .. Section_Count (S, R) - 1;

   procedure Lemma_Section_Fold (S : Store; Pool : Bytes; R : Position; B : Bytes; J : Offset) with
     Ghost,
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then J in 0 .. Section_Count (S, R) - 1
       and then Section_Parts (S, Pool, R, B, J),
     Post => Section_Image (S, Pool, R, B, J);

   procedure Lemma_Section_Unfold (S : Store; Pool : Bytes; R : Position; B : Bytes; J : Offset) with
     Ghost,
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then J in 0 .. Section_Count (S, R) - 1
       and then Section_Image (S, Pool, R, B, J),
     Post => Section_Parts (S, Pool, R, B, J);

   function Data_Parts (S : Store; Pool : Bytes; R : Position; B : Bytes) return Boolean is
     (for all J in 0 .. Section_Count (S, R) - 1 => Section_Image (S, Pool, R, B, J))
   with Ghost, Pre => Shaped (S, R) and then Sound (S, Pool);

   function Data_Image (S : Store; Pool : Bytes; R : Position; B : Bytes) return Boolean with
     Ghost,
     Pre => Shaped (S, R) and then Sound (S, Pool);

   procedure Lemma_Data_Fold (S : Store; Pool : Bytes; R : Position; B : Bytes) with
     Ghost,
     Pre  => Shaped (S, R) and then Sound (S, Pool) and then Data_Parts (S, Pool, R, B),
     Post => Data_Image (S, Pool, R, B);

   procedure Lemma_Data_Unfold (S : Store; Pool : Bytes; R : Position; B : Bytes) with
     Ghost,
     Pre  => Shaped (S, R) and then Sound (S, Pool) and then Data_Image (S, Pool, R, B),
     Post => Data_Parts (S, Pool, R, B);

   function Info_Parts (S : Store; Pool : Bytes; R : Position; B : Bytes) return Boolean is
     (Octets.Fits (B, Info_At (S, R), Entries_Rel)
      and then Table_Rel (S, R) <= U32_Last
      and then Encodes (S, Pool, Part (S, R, Reserved_0), B, Info_At (S, R) + Reserved_0_At)
      and then Encodes (S, Pool, Part (S, R, Reserved_1), B, Info_At (S, R) + Reserved_1_At)
      and then Encodes (S, Pool, Part (S, R, Reserved_2), B, Info_At (S, R) + Reserved_2_At)
      and then Word_Image (Block_List_Rel, B, Info_At (S, R) + Block_List_Rel_At)
      and then Word_Image (U32 (Table_Rel (S, R)), B, Info_At (S, R) + Name_Table_Rel_At)
      and then Word_Image (U32 (Block_Count (S, R) - 1), B, Info_At (S, R) + Block_List_Rel))
   with Ghost, Pre => Shaped (S, R) and then Sound (S, Pool);

   function Info_Image (S : Store; Pool : Bytes; R : Position; B : Bytes) return Boolean with
     Ghost,
     Pre => Shaped (S, R) and then Sound (S, Pool);

   procedure Lemma_Info_Fold (S : Store; Pool : Bytes; R : Position; B : Bytes) with
     Ghost,
     Pre  => Shaped (S, R) and then Sound (S, Pool) and then Info_Parts (S, Pool, R, B),
     Post => Info_Image (S, Pool, R, B);

   procedure Lemma_Info_Unfold (S : Store; Pool : Bytes; R : Position; B : Bytes) with
     Ghost,
     Pre  => Shaped (S, R) and then Sound (S, Pool) and then Info_Image (S, Pool, R, B),
     Post => Info_Parts (S, Pool, R, B);

   function Entries_Ready (S : Store; R : Position) return Boolean is
     (Shaped (S, R) and then Blocks_Placed (S, R) and then Data_Placed (S, R) and then Table_Rel (S, R) <= U32_Last)
   with Ghost;

   function Entry_Parts (S : Store; R : Position; B : Bytes; Bk : Offset) return Boolean is
     (Octets.Fits (B, Info_At (S, R) + Entry_Rel (Bk), Entry_Size)
      and then Word_Image (S (Block_Cell (S, R, Bk)).A, B, Info_At (S, R) + Entry_Rel (Bk))
      and then Word_Image (S (Block_Cell (S, R, Bk)).B - 1, B, Info_At (S, R) + Entry_Rel (Bk) + Entry_Count_At)
      and then
        Word_Image
          (U32 (Word_Size + Entry_Size * Block_Count (S, R) + Descriptor_Size * Before (S, R, Bk)),
           B,
           Info_At (S, R) + Entry_Rel (Bk) + Entry_Rel_At))
   with Ghost, Pre => Entries_Ready (S, R) and then Bk in 0 .. Block_Count (S, R) - 1;

   function Entry_Image (S : Store; R : Position; B : Bytes; Bk : Offset) return Boolean with
     Ghost,
     Pre => Entries_Ready (S, R) and then Bk in 0 .. Block_Count (S, R) - 1;

   procedure Lemma_Entry_Fold (S : Store; R : Position; B : Bytes; Bk : Offset) with
     Ghost,
     Pre  => Entries_Ready (S, R) and then Bk in 0 .. Block_Count (S, R) - 1 and then Entry_Parts (S, R, B, Bk),
     Post => Entry_Image (S, R, B, Bk);

   procedure Lemma_Entry_Unfold (S : Store; R : Position; B : Bytes; Bk : Offset) with
     Ghost,
     Pre  => Entries_Ready (S, R) and then Bk in 0 .. Block_Count (S, R) - 1 and then Entry_Image (S, R, B, Bk),
     Post => Entry_Parts (S, R, B, Bk);

   function Entries_Parts (S : Store; R : Position; B : Bytes) return Boolean is
     (for all Bk in 0 .. Block_Count (S, R) - 1 => Entry_Image (S, R, B, Bk))
   with Ghost, Pre => Entries_Ready (S, R);

   function Entries_Image (S : Store; R : Position; B : Bytes) return Boolean with
     Ghost,
     Pre => Entries_Ready (S, R);

   procedure Lemma_Entries_Fold (S : Store; R : Position; B : Bytes) with
     Ghost,
     Pre  => Entries_Ready (S, R) and then Entries_Parts (S, R, B),
     Post => Entries_Image (S, R, B);

   procedure Lemma_Entries_Unfold (S : Store; R : Position; B : Bytes) with
     Ghost,
     Pre  => Entries_Ready (S, R) and then Entries_Image (S, R, B),
     Post => Entries_Parts (S, R, B);

   function Descriptors_Ready (S : Store; R : Position) return Boolean is
     (Shaped (S, R)
      and then Covered (S, R, Data_Order)
      and then Covered (S, R, Name_Order)
      and then Data_Placed (S, R)
      and then Names_Placed (S, R))
   with Ghost;

   function Descriptor_Of (S : Store; R : Position; K : Offset) return Descriptor is
     ((Section_Id  => S (Field (S, R, K, Id)).A,
       Name_Offset =>
         (if Named (S, R, K) then U32 (Name_At (S, R, Rank (S, R, Name_Order, K))) else Unnamed),
       Sec_Rel     => U32 (Data_At (S, R, Rank (S, R, Data_Order, K)) - Header_Size),
       Word16      => S (Field (S, R, K, Word16)).A))
   with Ghost, Pre => Descriptors_Ready (S, R) and then K in 0 .. Section_Count (S, R) - 1;

   procedure Lemma_Slot_Bounds (S : Store; R : Position; K : Offset) with
     Ghost,
     Pre  => Descriptors_Ready (S, R) and then K in 0 .. Section_Count (S, R) - 1,
     Post =>
       Header_Size <= Data_At (S, R, Rank (S, R, Data_Order, K))
       and then Data_At (S, R, Rank (S, R, Data_Order, K)) <= U32_Last
       and then Name_At (S, R, Rank (S, R, Name_Order, K)) <= U32_Last;

   function Slot_Parts (S : Store; R : Position; B : Bytes; K : Offset) return Boolean is
     (Descriptor_Image (Descriptor_Of (S, R, K), B, Info_At (S, R) + Descriptor_Rel (S, R, K)))
   with Ghost, Pre => Descriptors_Ready (S, R) and then K in 0 .. Section_Count (S, R) - 1;

   function Slot_Image (S : Store; R : Position; B : Bytes; K : Offset) return Boolean with
     Ghost,
     Pre => Descriptors_Ready (S, R) and then K in 0 .. Section_Count (S, R) - 1;

   procedure Lemma_Slot_Fold (S : Store; R : Position; B : Bytes; K : Offset) with
     Ghost,
     Pre  => Descriptors_Ready (S, R) and then K in 0 .. Section_Count (S, R) - 1 and then Slot_Parts (S, R, B, K),
     Post => Slot_Image (S, R, B, K);

   procedure Lemma_Slot_Unfold (S : Store; R : Position; B : Bytes; K : Offset) with
     Ghost,
     Pre  => Descriptors_Ready (S, R) and then K in 0 .. Section_Count (S, R) - 1 and then Slot_Image (S, R, B, K),
     Post => Slot_Parts (S, R, B, K);

   function Descriptors_Parts (S : Store; R : Position; B : Bytes) return Boolean is
     (for all K in 0 .. Section_Count (S, R) - 1 => Slot_Image (S, R, B, K))
   with Ghost, Pre => Descriptors_Ready (S, R);

   function Descriptors_Image (S : Store; R : Position; B : Bytes) return Boolean with
     Ghost,
     Pre => Descriptors_Ready (S, R);

   procedure Lemma_Descriptors_Fold (S : Store; R : Position; B : Bytes) with
     Ghost,
     Pre  => Descriptors_Ready (S, R) and then Descriptors_Parts (S, R, B),
     Post => Descriptors_Image (S, R, B);

   procedure Lemma_Descriptors_Unfold (S : Store; R : Position; B : Bytes) with
     Ghost,
     Pre  => Descriptors_Ready (S, R) and then Descriptors_Image (S, R, B),
     Post => Descriptors_Parts (S, R, B);

   function Name_Parts (S : Store; Pool : Bytes; R : Position; B : Bytes; J : Offset) return Boolean is
     (if Named (S, R, Order_Of (S, R, Name_Order, J))
      then
        Encodes
          (S,
           Pool,
           Field (S, R, Order_Of (S, R, Name_Order, J), Name),
           B,
           Sat (Table_At (S, R), Name_At (S, R, J))))
   with Ghost, Pre => Shaped (S, R) and then Sound (S, Pool) and then J in 0 .. Section_Count (S, R) - 1;

   function Name_Image (S : Store; Pool : Bytes; R : Position; B : Bytes; J : Offset) return Boolean with
     Ghost,
     Pre => Shaped (S, R) and then Sound (S, Pool) and then J in 0 .. Section_Count (S, R) - 1;

   procedure Lemma_Name_Fold (S : Store; Pool : Bytes; R : Position; B : Bytes; J : Offset) with
     Ghost,
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then J in 0 .. Section_Count (S, R) - 1
       and then Name_Parts (S, Pool, R, B, J),
     Post => Name_Image (S, Pool, R, B, J);

   procedure Lemma_Name_Unfold (S : Store; Pool : Bytes; R : Position; B : Bytes; J : Offset) with
     Ghost,
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then J in 0 .. Section_Count (S, R) - 1
       and then Name_Image (S, Pool, R, B, J),
     Post => Name_Parts (S, Pool, R, B, J);

   function Names_Parts (S : Store; Pool : Bytes; R : Position; B : Bytes) return Boolean is
     (for all J in 0 .. Section_Count (S, R) - 1 => Name_Image (S, Pool, R, B, J))
   with Ghost, Pre => Shaped (S, R) and then Sound (S, Pool);

   function Names_Image (S : Store; Pool : Bytes; R : Position; B : Bytes) return Boolean with
     Ghost,
     Pre => Shaped (S, R) and then Sound (S, Pool);

   procedure Lemma_Names_Fold (S : Store; Pool : Bytes; R : Position; B : Bytes) with
     Ghost,
     Pre  => Shaped (S, R) and then Sound (S, Pool) and then Names_Parts (S, Pool, R, B),
     Post => Names_Image (S, Pool, R, B);

   procedure Lemma_Names_Unfold (S : Store; Pool : Bytes; R : Position; B : Bytes) with
     Ghost,
     Pre  => Shaped (S, R) and then Sound (S, Pool) and then Names_Image (S, Pool, R, B),
     Post => Names_Parts (S, Pool, R, B);

   function Trailer_Image (S : Store; Pool : Bytes; R : Position; B : Bytes) return Boolean is
     (Encodes (S, Pool, Part (S, R, Trailer), B, Names_End (S, R)))
   with Ghost, Pre => Shaped (S, R) and then Sound (S, Pool);

   function Image_Encodes (S : Store; Pool : Bytes; R : Position; B : Bytes) return Boolean is
     (Well_Formed (S, Pool, R)
      and then B'Length = Image_End (S, R)
      and then Header_Image (S, Pool, R, B, 0)
      and then Copy_Image (S, Pool, R, B)
      and then Data_Image (S, Pool, R, B)
      and then Info_Image (S, Pool, R, B)
      and then Entries_Image (S, R, B)
      and then Descriptors_Image (S, R, B)
      and then Names_Image (S, Pool, R, B)
      and then Trailer_Image (S, Pool, R, B))
   with Ghost;

end Lw.Images;
