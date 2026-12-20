describe("PDF document module", function()
    local DocumentRegistry

    setup(function()
        require("commonrequire")
        DocumentRegistry = require("document/documentregistry")
    end)

    local doc
    it("should open document", function()
        local sample_pdf = "spec/front/unit/data/tall.pdf"
        doc = DocumentRegistry:openDocument(sample_pdf)
        assert.truthy(doc)
    end)
    it("should get page dimensions", function()
        local dimen = doc:getPageDimensions(1, 1, 0)
        assert.are.same(dimen.w, 567)
        assert.are.same(dimen.h, 1418)
    end)
    it("should get cover image", function()
        local image = doc:getCoverPageImage()
        assert.truthy(image)
        assert.are.same(320, image:getWidth())
        assert.are.same(800, image:getHeight())
    end)
    local pos0 = {page = 1, x = 0, y = 20}
    local pos1 = {page = 1, x = 300, y = 120}
    local pboxes = {
        {x = 26, y = 42, w = 240, h = 22},
        {x = 48, y = 82, w = 185, h = 22},
    }
    it("should clip page rect to PNG file", function()
        doc:clipPagePNGFile(pos0, pos1, nil, nil, "/tmp/clip0.png")
        doc:clipPagePNGFile(pos0, pos1, pboxes, "lighten", "/tmp/clip1.png")
    end)
    it("should clip page rect to PNG string", function()
        local clip0 = doc:clipPagePNGString(pos0, pos1, nil, nil)
        assert.truthy(clip0)
        local clip1 = doc:clipPagePNGString(pos0, pos1, pboxes, "lighten")
        assert.truthy(clip1)
    end)
    it("should close document", function()
        doc:close()
    end)
end)

describe("EPUB document module", function()
    local DocumentRegistry, cre

    setup(function()
        require("commonrequire")
        cre = require("libs/libkoreader-cre")
        DocumentRegistry = require("document/documentregistry")
    end)

    local doc
    it("should open document", function()
        doc = DocumentRegistry:openDocument("spec/front/unit/data/juliet.epub")
        assert.truthy(doc)
    end)
    it("should get cover image", function()
        local image = doc:getCoverPageImage()
        assert.truthy(image)
        assert.are.same(520, image:getWidth())
        assert.are.same(800, image:getHeight())
    end)
    it("should register droid sans fallback", function()
        local face_list = cre.getFontFaces()
        local has_droid_sans = false
        for i, v in ipairs(face_list) do
            if v == "Droid Sans Mono" then
                has_droid_sans = true
                break
            end
        end
        assert.is_true(has_droid_sans)
        assert.is_true(#face_list >= 10)
    end)
    it("should close document", function()
        doc:close()
    end)
end)

describe("MOBI/KF8 document module", function()
    local DocumentRegistry

    setup(function()
        require("commonrequire")
        DocumentRegistry = require("document/documentregistry")
    end)

    local data_dir = "spec/front/unit/data/"

    -- Opens a sample, and returns the document and the HTML of its body.
    local function open(name)
        local doc = DocumentRegistry:openDocument(data_dir .. name)
        assert.truthy(doc)
        doc:render()
        local html = doc:getHTMLFromXPointer("/body", 0) or doc:getHTMLFromXPointer("/html/body", 0)
        assert.truthy(html)
        return doc, html
    end

    local function tocTitles(doc)
        local titles = {}
        for _, entry in ipairs(doc:getToc()) do
            table.insert(titles, entry.title)
        end
        return titles
    end

    local chapters = { "Chapter One: The Lighthouse", "Chapter Two: The Storm", "Chapter Three: The Ship" }

    it("should open a plain MOBI file", function()
        local doc, html = open("mobi-control.mobi")
        assert.are.same("PDB", doc._document:getDocumentFormat())
        assert.are.same(chapters, tocTitles(doc))
        assert.truthy(html:find("THE END", 1, true))
        doc:close()
    end)

    it("should decompress HUFF/CDIC text", function()
        local doc, html = open("mobi-huffcdic.mobi")
        assert.truthy(html:find("If you can read this, it was decompressed.", 1, true))
        assert.truthy(html:find("THE END", 1, true))
        assert.are.same(chapters, tocTitles(doc))
        doc:close()
    end)

    it("should give up on HUFF/CDIC text that would expand to terabytes", function()
        -- Without limits, decoding this 5 KB file runs out of memory
        local doc = DocumentRegistry:openDocument(data_dir .. "mobi-huffbomb.mobi")
        if doc then
            doc:render()
            local html = doc:getHTMLFromXPointer("/body", 0) or doc:getHTMLFromXPointer("/html/body", 0)
            assert.falsy(html and html:find("AAAA", 1, true))
            doc:close()
        end
    end)

    it("should find KF8 flows past the header's text length", function()
        local doc, html = open("kf8-textlength.azw3")
        assert.are.same("EPUB", doc._document:getDocumentFormat())
        assert.truthy(html:find('StyleSheet="flows/0001.css"', 1, true))
        doc:close()
    end)

    local function checkKF8Structure(name, title)
        local doc, html = open(name)
        assert.are.same("EPUB", doc._document:getDocumentFormat())
        assert.are.same(title, doc:getProps().title)
        assert.falsy(html:find("kindle:", 1, true))
        -- skeletons and fragments: one file per chapter
        assert.truthy(html:find('Source="text/0000.xhtml"', 1, true))
        assert.truthy(html:find('Source="text/0001.xhtml"', 1, true))
        -- resources and flows
        assert.truthy(html:find('src="resources/00001.png"', 1, true))
        assert.truthy(html:find('src="flows/0002.svg"', 1, true))
        local cover = doc:getCoverPageImage()
        assert.truthy(cover)
        assert.are.same(16, cover:getWidth())
        -- kindle:pos links point to the element they target
        local target = html:match('<a href="#([^"]+)">Go to the link target')
        assert.truthy(target)
        assert.truthy(html:find('<p id="' .. target .. '" aid="5" class="target">', 1, true))
        local back = html:match('<a href="#([^"]+)">Back to chapter one')
        assert.truthy(back)
        assert.truthy(html:find('<h2 id="' .. back .. '" aid="1">Chapter One', 1, true))
        -- nested NCX
        local toc = doc:getToc()
        assert.are.same({ "Chapter One", "Chapter Two", "The Link Target" }, tocTitles(doc))
        assert.are.same(2, toc[3].depth)
        assert.are.same("/body[1]/DocFragment[2]/body[1]/p[2].0", toc[3].xpointer)
        doc:close()
    end

    it("should rebuild KF8 files, links, images and TOC", function()
        checkKF8Structure("kf8-structure.azw3", "KF8 Structure Sample")
    end)

    it("should re-anchor KF8 fragments whose insert position falls inside a tag", function()
        checkKF8Structure("kf8-insertpos.azw3", "KF8 Insert Position Sample")
    end)

    -- juliet.azw3 is juliet.epub converted by calibre (ebook-convert, default
    -- options), which adds an HTML table of contents page at the end.
    it("should read a calibre-made KF8 file like its EPUB source", function()
        local epub, epub_html = open("juliet.epub")
        local azw3, azw3_html = open("juliet.azw3")
        assert.are.same("EPUB", azw3._document:getDocumentFormat())
        assert.are.same(epub:getProps().title, azw3:getProps().title)
        assert.falsy(azw3_html:find("kindle:", 1, true))
        assert.truthy(azw3:getCoverPageImage())
        local epub_toc = tocTitles(epub)
        assert.are.same(33, #epub_toc)
        assert.are.same(epub_toc, tocTitles(azw3))
        local function words(html)
            local text = html:gsub("<[^>]*>", " "):gsub("&[^;]+;", " ")
            local t = {}
            for w in text:gmatch("%S+") do table.insert(t, w) end
            return t
        end
        local epub_words, azw3_words = words(epub_html), words(azw3_html)
        -- the same text, followed by calibre's table of contents page
        assert.truthy(#azw3_words - #epub_words > 0 and #azw3_words - #epub_words < 300)
        assert.are.same(table.concat(epub_words, " "),
                        table.concat(azw3_words, " ", 1, #epub_words))
        assert.are.same("Table of Contents", table.concat(azw3_words, " ", #epub_words + 1, #epub_words + 3))
        epub:close()
        azw3:close()
    end)

    it("should not crash on a truncated KF8 file", function()
        local f = assert(io.open(data_dir .. "kf8-structure.azw3", "rb"))
        local data = f:read("*a")
        f:close()
        local truncated = os.tmpname() .. ".azw3"
        f = assert(io.open(truncated, "wb"))
        f:write(data:sub(1, math.floor(#data / 2)))
        f:close()
        local doc = DocumentRegistry:openDocument(truncated)
        if doc then
            doc:render()
            doc:close()
        end
        os.remove(truncated)
    end)
end)
